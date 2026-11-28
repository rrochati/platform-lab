# ---------------------------------------------------------------------------
# Prescaling: raise HPA floors before predictable traffic peaks.
#
#   HPA annotations ──> prescaling-exporter ──> Prometheus ──> prometheus-adapter
#   prescaling_events ─┘   (prescaling_min_replicas)            (external.metrics.k8s.io)
#                                                                      │
#   HPA External metric, target AverageValue 1 ─> desiredReplicas = metric value
#
# Pending pods created by a prescale are what make Karpenter add nodes, so
# start each window early enough to cover node launch + pod startup.
# ---------------------------------------------------------------------------

locals {
  prometheus_namespace = "monitoring"
  prometheus_url       = "http://prometheus-server.${local.prometheus_namespace}.svc"
}

resource "helm_release" "prometheus" {
  count = var.enable_prescaling ? 1 : 0

  name             = "prometheus"
  namespace        = local.prometheus_namespace
  create_namespace = true
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "prometheus"
  version          = var.prometheus_chart_version
  wait             = true

  values = [yamlencode({
    # Only the server: this Prometheus exists to feed prometheus-adapter
    alertmanager             = { enabled = false }
    kube-state-metrics       = { enabled = false }
    prometheus-node-exporter = { enabled = false }
    prometheus-pushgateway   = { enabled = false }

    server = {
      # Lab: metrics are rebuilt within a scrape after a restart, no EBS volume needed
      persistentVolume = { enabled = false }
      retention        = "2d"
      resources = {
        requests = { cpu = "100m", memory = "256Mi" }
        limits   = { memory = "512Mi" }
      }
    }

    # Scrape the exporter directly through its Service, faster than the
    # 1m default so a window start reaches the HPA quickly.
    extraScrapeConfigs = yamlencode([{
      job_name        = "prescaling-exporter"
      scrape_interval = "15s"
      static_configs = [{
        targets = ["prescaling-exporter.${local.prometheus_namespace}.svc:9100"]
      }]
    }])
  })]

  depends_on = [module.eks]
}

resource "helm_release" "prometheus_adapter" {
  count = var.enable_prescaling ? 1 : 0

  name       = "prometheus-adapter"
  namespace  = local.prometheus_namespace
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "prometheus-adapter"
  version    = var.prometheus_adapter_chart_version
  wait       = true

  values = [yamlencode({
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
  })]

  depends_on = [helm_release.prometheus]
}

resource "helm_release" "prescaling_exporter" {
  count = var.enable_prescaling ? 1 : 0

  name      = "prescaling-exporter"
  namespace = local.prometheus_namespace
  chart     = "${path.module}/charts/prescaling-exporter"
  wait      = true

  values = [yamlencode({
    timezone = var.prescaling_timezone
    events   = var.prescaling_events
  })]

  depends_on = [helm_release.prometheus]
}

# Warn (not fail) when prescaled pods would have to fit on the single
# system node: a t4g.medium holds 17 pods and the stack itself uses ~14.
check "prescaling_needs_node_capacity" {
  assert {
    condition     = !var.enable_prescaling || var.enable_karpenter
    error_message = "enable_prescaling is on without enable_karpenter: prescaled replicas must fit on the system node group. Enable Karpenter or raise system_node_desired_size."
  }
}
