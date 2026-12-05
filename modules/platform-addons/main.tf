# Composition of the optional cluster add-ons, each behind a switch. One
# Terragrunt unit per cluster ("platform") applies it, so add-ons can be
# switched on and off without touching the cluster or the network.
#
# Expects the aws, kubernetes and helm providers to be configured by the
# caller (the platform unit generates kubernetes and helm for the cluster).

module "karpenter" {
  source = "../karpenter"
  count  = var.enable_karpenter ? 1 : 0

  cluster_name       = var.cluster_name
  subnet_ids         = var.node_subnet_ids
  security_group_ids = var.node_security_group_ids
  zones              = var.zones
  chart_version      = var.karpenter_version
  capacity_types     = var.karpenter_capacity_types
  max_instance_cpu   = var.karpenter_max_instance_cpu
  cpu_limit          = var.karpenter_cpu_limit
  tags               = var.tags
}

module "ebs_storage" {
  source = "../ebs-storage"
  count  = var.enable_ebs_csi ? 1 : 0

  cluster_name  = var.cluster_name
  addon_version = lookup(var.addon_versions, "aws-ebs-csi-driver", null)
  tags          = var.tags
}

module "logging" {
  source = "../logging"
  count  = var.enable_fluent_bit ? 1 : 0

  cluster_name       = var.cluster_name
  addon_version      = lookup(var.addon_versions, "fluent-bit", null)
  log_retention_days = var.log_retention_days
  tags               = var.tags
}

module "prescaling" {
  source = "../prescaling"
  count  = var.enable_prescaling ? 1 : 0

  cluster_name                 = var.cluster_name
  metrics_server_addon_version = lookup(var.addon_versions, "metrics-server", null)
  timezone                     = var.prescaling_timezone
  events                       = var.prescaling_events

  exporter_image_repository        = var.prescaling_exporter_image_repository
  exporter_image_tag               = var.prescaling_exporter_image_tag
  prometheus_chart_version         = var.prometheus_chart_version
  prometheus_adapter_chart_version = var.prometheus_adapter_chart_version

  tags = var.tags
}

# --- Sanity checks (warnings, not errors) ---------------------------------

check "workloads_have_nodes" {
  assert {
    condition     = var.enable_karpenter || !var.dedicated_system_nodes
    error_message = "The system node group is tainted (dedicated_system_nodes) but Karpenter is off: application pods have nowhere to run."
  }
}

# A t4g.medium holds 17 pods. The system pods plus the prescaling stack (pinned
# there) and Fluent Bit already use ~13, so prescaled replicas need Karpenter.
check "prescaling_needs_node_capacity" {
  assert {
    condition     = !var.enable_prescaling || var.enable_karpenter
    error_message = "enable_prescaling is on without enable_karpenter: prescaled replicas must fit on the system node group. Enable Karpenter or raise system_node_desired_size."
  }
}
