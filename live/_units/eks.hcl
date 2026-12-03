# EKS unit: control plane, core add-ons, system node group.
# Included by live/<account>/<region>/<env>/clusters/<cluster>/eks/terragrunt.hcl.

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/live/context.hcl").locals
}

terraform {
  source = "${local.ctx.module_prefix}eks-cluster${local.ctx.module_suffix}"
}

dependency "network" {
  config_path = "${local.ctx.env_dir}/network/${local.ctx.cluster.vpc}"

  # Lets plan/validate run before the network exists
  mock_outputs = {
    vpc_id             = "vpc-00000000000000000"
    private_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002"]
    node_subnet_ids    = ["subnet-00000000000000003", "subnet-00000000000000004"]
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

inputs = {
  name               = local.ctx.cluster_name
  kubernetes_version = local.ctx.cluster.kubernetes_version
  addon_versions     = local.ctx.cluster.addon_versions

  vpc_id                   = dependency.network.outputs.vpc_id
  control_plane_subnet_ids = dependency.network.outputs.private_subnet_ids
  node_subnet_ids          = dependency.network.outputs.node_subnet_ids

  endpoint_public_access       = true
  endpoint_public_access_cidrs = local.ctx.cluster.endpoint_public_access_cidrs

  system_node_instance_types = local.ctx.cluster.system_node_instance_types
  system_node_min_size       = local.ctx.cluster.system_node_min_size
  system_node_max_size       = local.ctx.cluster.system_node_max_size
  system_node_desired_size   = local.ctx.cluster.system_node_desired_size
  dedicated_system_nodes     = local.ctx.cluster.dedicated_system_nodes
}
