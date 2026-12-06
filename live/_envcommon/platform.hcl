# ---------------------------------------------------------------------------------------------------------------------
# COMMON TERRAGRUNT CONFIGURATION: platform
# Optional add-ons (Karpenter, EBS CSI, Fluent Bit, prescaling), each behind a switch set in the unit's terragrunt.hcl.
# Used by <env>/clusters/<cluster>/platform/. Merged into the unit's terragrunt.hcl via an include block, which sets
# terraform.source.
#
# The cluster comes from the eks unit's outputs, so it never changes in the same apply that uses the kubernetes and
# helm providers.
# ---------------------------------------------------------------------------------------------------------------------

locals {
  # Automatically load the variables of the levels this component needs
  common_vars      = read_terragrunt_config(find_in_parent_folders("common.hcl"))
  region_vars      = read_terragrunt_config(find_in_parent_folders("region.hcl"))
  environment_vars = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  cluster_vars     = read_terragrunt_config(find_in_parent_folders("cluster.hcl"))

  # Extract out common variables for reuse
  project      = local.common_vars.locals.project
  env          = local.environment_vars.locals.environment
  env_dir      = dirname(find_in_parent_folders("env.hcl"))
  cluster      = local.cluster_vars.locals
  cluster_name = "${local.project}-${local.env}-${local.cluster.cluster}"

  # Same as the provider's default tags in root.hcl. Karpenter also needs them for the EC2 instances it launches.
  tags = {
    Project       = local.project
    Environment   = local.env
    ManagedBy     = "terragrunt"
    TerraformPath = trimprefix(get_terragrunt_dir(), "${get_repo_root()}/")
    Cluster       = local.cluster_name
  }

  # Expose the module source so each environment can pick its version (see _envcommon/network.hcl)
  base_source_url  = "git::${local.common_vars.locals.modules_repo}//modules/platform-addons"
  local_source_url = "${get_repo_root()}/modules//platform-addons"
}

# The VPC named in cluster.hcl
dependency "network" {
  config_path = "${local.env_dir}/network/${local.cluster.vpc}"

  mock_outputs = {
    azs             = ["us-east-1a", "us-east-1b"]
    node_subnet_ids = ["subnet-00000000000000003", "subnet-00000000000000004"]
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

dependency "eks" {
  config_path = "${get_terragrunt_dir()}/../eks"

  mock_outputs = {
    cluster_name                       = "mock"
    cluster_endpoint                   = "https://mock.invalid"
    cluster_certificate_authority_data = "bW9jaw=="
    node_security_group_id             = "sg-00000000000000000"
    dedicated_system_nodes             = false
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

# Kubernetes and Helm authenticate with the identity running Terragrunt
# (cluster creator = cluster admin). Requires the AWS CLI locally.
generate "provider_k8s" {
  path      = "provider_k8s.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    locals {
      k8s_exec = {
        api_version = "client.authentication.k8s.io/v1beta1"
        command     = "aws"
        args        = ["eks", "get-token", "--cluster-name", "${dependency.eks.outputs.cluster_name}", "--region", "${local.region_vars.locals.aws_region}"]
      }
    }

    provider "kubernetes" {
      host                   = "${dependency.eks.outputs.cluster_endpoint}"
      cluster_ca_certificate = base64decode("${dependency.eks.outputs.cluster_certificate_authority_data}")

      exec {
        api_version = local.k8s_exec.api_version
        command     = local.k8s_exec.command
        args        = local.k8s_exec.args
      }
    }

    provider "helm" {
      kubernetes = {
        host                   = "${dependency.eks.outputs.cluster_endpoint}"
        cluster_ca_certificate = base64decode("${dependency.eks.outputs.cluster_certificate_authority_data}")
        exec                   = local.k8s_exec
      }
    }
  EOF
}

# ---------------------------------------------------------------------------------------------------------------------
# MODULE PARAMETERS
# ---------------------------------------------------------------------------------------------------------------------
inputs = {
  cluster_name            = dependency.eks.outputs.cluster_name
  dedicated_system_nodes  = dependency.eks.outputs.dedicated_system_nodes
  node_subnet_ids         = dependency.network.outputs.node_subnet_ids
  node_security_group_ids = [dependency.eks.outputs.node_security_group_id]
  zones                   = dependency.network.outputs.azs
  addon_versions          = try(local.cluster.addon_versions, {}) # unset: most recent

  # Default tags come from the provider; Karpenter also needs them for the
  # EC2 instances it launches.
  tags = local.tags
}
