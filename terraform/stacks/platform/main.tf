# Stack 3 of 3: optional add-ons, each a switch. Everything here can be
# destroyed and re-created without touching the cluster or the network.
# Reads the network and cluster stacks' outputs; apply them first.

locals {
  stack = "platform"
}

data "terraform_remote_state" "network" {
  backend = "s3"
  config = {
    bucket = local.state_bucket
    key    = "network/terraform.tfstate"
    region = var.aws_region
  }
}

data "terraform_remote_state" "cluster" {
  backend = "s3"
  config = {
    bucket = local.state_bucket
    key    = "cluster/terraform.tfstate"
    region = var.aws_region
  }
}

locals {
  network = data.terraform_remote_state.network.outputs
  cluster = data.terraform_remote_state.cluster.outputs
}

module "karpenter" {
  source = "../../modules/karpenter"
  count  = var.enable_karpenter ? 1 : 0

  cluster_name     = local.cluster.cluster_name
  zones            = local.network.azs
  chart_version    = var.karpenter_version
  capacity_types   = var.karpenter_capacity_types
  max_instance_cpu = var.karpenter_max_instance_cpu
  cpu_limit        = var.karpenter_cpu_limit
  tags             = local.tags
}

module "ebs_storage" {
  source = "../../modules/ebs-storage"
  count  = var.enable_ebs_csi ? 1 : 0

  cluster_name    = local.cluster.cluster_name
  cluster_version = local.cluster.cluster_version
}

module "logging" {
  source = "../../modules/logging"
  count  = var.enable_fluent_bit ? 1 : 0

  cluster_name       = local.cluster.cluster_name
  cluster_version    = local.cluster.cluster_version
  log_retention_days = var.log_retention_days
}

module "prescaling" {
  source = "../../modules/prescaling"
  count  = var.enable_prescaling ? 1 : 0

  cluster_name    = local.cluster.cluster_name
  cluster_version = local.cluster.cluster_version
  timezone        = var.prescaling_timezone
  events          = var.prescaling_events

  prometheus_chart_version         = var.prometheus_chart_version
  prometheus_adapter_chart_version = var.prometheus_adapter_chart_version
}

# --- Cross-stack sanity checks (warnings, not errors) ------------------------

check "workloads_have_nodes" {
  assert {
    condition     = var.enable_karpenter || !local.cluster.dedicated_system_nodes
    error_message = "The system node group is tainted (dedicated_system_nodes in the cluster stack) but Karpenter is off: application pods have nowhere to run."
  }
}

# A t4g.medium holds 17 pods and the prescaling stack itself uses ~14
check "prescaling_needs_node_capacity" {
  assert {
    condition     = !var.enable_prescaling || var.enable_karpenter
    error_message = "enable_prescaling is on without enable_karpenter: prescaled replicas must fit on the system node group. Enable Karpenter or raise system_node_desired_size."
  }
}
