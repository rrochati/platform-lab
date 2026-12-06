# ---------------------------------------------------------------------------
# Prescaling: raise HPA floors before predictable traffic peaks.
#
#   HPA annotations ──> prescaling-exporter ──> Prometheus ──> prometheus-adapter
#   events ────────────┘   (prescaling_min_replicas)            (external.metrics.k8s.io)
#                                                                      │
#   HPA External metric, target AverageValue 1 ─> desiredReplicas = metric value
#
# Pending pods created by a prescale are what make Karpenter add nodes, so
# start each window early enough to cover node launch + pod startup.
# ---------------------------------------------------------------------------

locals {
  prometheus_url = "http://prometheus-server.${var.namespace}.svc"

  # The whole chain that feeds the HPAs, plus kube-state-metrics, runs on
  # the on-demand system node group (label role=system from the eks-cluster
  # module), tolerating its CriticalAddonsOnly taint. Off Spot, so a node
  # consolidation or interruption doesn't drop the prescaling metric or
  # Prometheus's history (it has no persistent volume).
  scheduling = {
    nodeSelector = var.run_on_system_nodes ? { role = "system" } : {}
    tolerations = var.run_on_system_nodes ? [{
      key      = "CriticalAddonsOnly"
      operator = "Exists"
      effect   = "NoSchedule"
    }] : []
  }
}

# The add-on's most recent version for the cluster's Kubernetes version, when
# none is set
data "aws_eks_cluster" "this" {
  count = var.metrics_server_addon_version == null && var.install_metrics_server ? 1 : 0

  name = var.cluster_name
}

data "aws_eks_addon_version" "latest" {
  count = var.metrics_server_addon_version == null && var.install_metrics_server ? 1 : 0

  addon_name         = "metrics-server"
  kubernetes_version = data.aws_eks_cluster.this[0].version
  most_recent        = true
}

# Resource metrics (CPU/memory) for the HPAs' reactive side
resource "aws_eks_addon" "metrics_server" {
  count = var.install_metrics_server ? 1 : 0

  cluster_name  = var.cluster_name
  addon_name    = "metrics-server"
  addon_version = var.metrics_server_addon_version != null ? var.metrics_server_addon_version : data.aws_eks_addon_version.latest[0].version

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  preserve                    = false

  tags = var.tags
}

resource "helm_release" "prometheus" {
  name             = "prometheus"
  namespace        = var.namespace
  create_namespace = true
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "prometheus"
  version          = var.prometheus_chart_version
  wait             = true

  values = [yamlencode({
    # The server feeds prometheus-adapter. kube-state-metrics adds the HPA
    # and Deployment replica series, to graph a prescaling window afterwards
    # (kube_horizontalpodautoscaler_status_desired_replicas and friends).
    alertmanager             = { enabled = false }
    kube-state-metrics       = merge({ enabled = true }, local.scheduling)
    prometheus-node-exporter = { enabled = false }
    prometheus-pushgateway   = { enabled = false }

    server = merge(local.scheduling, {
      # Metrics are rebuilt within a scrape after a restart, no EBS volume needed
      persistentVolume = { enabled = false }
      retention        = "2d"
      resources = {
        requests = { cpu = "100m", memory = "256Mi" }
        limits   = { memory = "512Mi" }
      }
    })

    # Scrape the exporter directly through its Service, faster than the
    # 1m default so a window start reaches the HPA quickly.
    extraScrapeConfigs = yamlencode([{
      job_name        = "prescaling-exporter"
      scrape_interval = "15s"
      static_configs = [{
        targets = ["prescaling-exporter.${var.namespace}.svc:9100"]
      }]
    }])
  })]
}

resource "helm_release" "prometheus_adapter" {
  name       = "prometheus-adapter"
  namespace  = var.namespace
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "prometheus-adapter"
  version    = var.prometheus_adapter_chart_version
  wait       = true

  values = [yamlencode(merge(local.scheduling, {
    prometheus = {
      url  = local.prometheus_url
      port = 80
    }
    # Re-discover series every 30s so a newly annotated HPA's metric is found quickly
    metricsRelistInterval = "30s"

    # Serve only what we need: one external metric. metrics-server keeps
    # metrics.k8s.io; no custom.metrics.k8s.io APIService is registered.
    rules = {
      default = false
      external = [{
        seriesQuery = "prescaling_min_replicas{hpa_namespace!=\"\",hpa_name!=\"\"}"
        resources = {
          # Restricts each HPA to series from its own namespace
          overrides = { hpa_namespace = { resource = "namespace" } }
        }
        name = {
          matches = "^prescaling_min_replicas$"
          as      = "prescaling_min_replicas"
        }
        # max() dedups if the exporter ever runs more than one replica
        metricsQuery = "max(<<.Series>>{<<.LabelMatchers>>})"
      }]
    }

    resources = {
      requests = { cpu = "20m", memory = "64Mi" }
      limits   = { memory = "128Mi" }
    }
  }))]

  depends_on = [helm_release.prometheus]
}

resource "helm_release" "prescaling_exporter" {
  name      = "prescaling-exporter"
  namespace = var.namespace
  chart     = "${path.module}/charts/prescaling-exporter"
  wait      = true

  values = [yamlencode(merge(local.scheduling, {
    image = {
      repository = var.exporter_image_repository
      tag        = var.exporter_image_tag
    }
    timezone = var.timezone
    events   = var.events
  }))]

  depends_on = [helm_release.prometheus]
}
