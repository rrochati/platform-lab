# ---------------------------------------------------------------------------------------------------------------------
# COMMON TERRAGRUNT CONFIGURATION: eks
# Control plane, core add-ons, system node group. Used by <env>/clusters/<cluster>/eks/, with the cluster's settings
# in ../cluster.hcl. Merged into the unit's terragrunt.hcl via an include block, which sets terraform.source.
# ---------------------------------------------------------------------------------------------------------------------

locals {
  # Automatically load the variables of the levels this component needs
  common_vars      = read_terragrunt_config(find_in_parent_folders("common.hcl"))
  environment_vars = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  cluster_vars     = read_terragrunt_config(find_in_parent_folders("cluster.hcl"))

  # Extract out common variables for reuse
  env_dir      = dirname(find_in_parent_folders("env.hcl"))
  cluster      = local.cluster_vars.locals
  cluster_name = "${local.common_vars.locals.project}-${local.environment_vars.locals.environment}-${local.cluster.cluster}"

  # Expose the module source so each environment can pick its version (see _envcommon/network.hcl)
  base_source_url  = "git::${local.common_vars.locals.modules_repo}//modules/eks-cluster"
  local_source_url = "${get_repo_root()}/modules//eks-cluster"
}

# The VPC named in cluster.hcl
dependency "network" {
  config_path = "${local.env_dir}/network/${local.cluster.vpc}"

  # Lets plan/validate run before the network exists
  mock_outputs = {
    vpc_id             = "vpc-00000000000000000"
    private_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002"]
    node_subnet_ids    = ["subnet-00000000000000003", "subnet-00000000000000004"]
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

# ---------------------------------------------------------------------------------------------------------------------
# MODULE PARAMETERS
# ---------------------------------------------------------------------------------------------------------------------
inputs = {
  name = local.cluster_name
  # Optional in cluster.hcl: unset means the most recent version
  kubernetes_version = try(local.cluster.kubernetes_version, null)
  addon_versions     = try(local.cluster.addon_versions, {})

  vpc_id                   = dependency.network.outputs.vpc_id
  control_plane_subnet_ids = dependency.network.outputs.private_subnet_ids
  node_subnet_ids          = dependency.network.outputs.node_subnet_ids

  endpoint_public_access       = true
  endpoint_public_access_cidrs = local.cluster.endpoint_public_access_cidrs

  system_node_instance_types = local.cluster.system_node_instance_types
  system_node_min_size       = local.cluster.system_node_min_size
  system_node_max_size       = local.cluster.system_node_max_size
  system_node_desired_size   = local.cluster.system_node_desired_size
  dedicated_system_nodes     = local.cluster.dedicated_system_nodes
}
