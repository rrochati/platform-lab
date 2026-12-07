# ---------------------------------------------------------------------------------------------------------------------
# COMMON TERRAGRUNT CONFIGURATION: workload-identity
# The IAM role of one workload (namespace + service account) on a cluster, with EKS Pod Identity. Used by
# <env>/clusters/<cluster>/workloads/<workload>/. The unit's terragrunt.hcl sets terraform.source, namespace,
# service_account, and the buckets it reads or writes (through dependency blocks on <env>/storage/<bucket>).
# ---------------------------------------------------------------------------------------------------------------------

locals {
  # Automatically load the variables of the levels this component needs
  common_vars = read_terragrunt_config(find_in_parent_folders("common.hcl"))

  # Expose the module source so each environment can pick its version (see _envcommon/network.hcl)
  base_source_url  = "git::${local.common_vars.locals.modules_repo}//modules/workload-identity"
  local_source_url = "${get_repo_root()}/modules//workload-identity"
}

# The cluster this workload runs on: <cluster>/eks
dependency "eks" {
  config_path = "${get_terragrunt_dir()}/../../eks"

  mock_outputs = {
    cluster_name = "mock"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

# ---------------------------------------------------------------------------------------------------------------------
# MODULE PARAMETERS
# ---------------------------------------------------------------------------------------------------------------------
inputs = {
  cluster_name = dependency.eks.outputs.cluster_name
}
