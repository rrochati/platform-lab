# Platform unit: optional add-ons (Karpenter, EBS CSI, Fluent Bit,
# prescaling), each behind a switch set in the unit's terragrunt.hcl.
# Included by live/<account>/<region>/<env>/clusters/<cluster>/platform/terragrunt.hcl.
#
# The cluster comes from the eks unit's outputs, so it never changes in the
# same apply that uses the kubernetes and helm providers.

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/live/context.hcl").locals
}

terraform {
  source = "${local.ctx.module_prefix}platform-addons${local.ctx.module_suffix}"
}

dependency "network" {
  config_path = "${local.ctx.env_dir}/network/${local.ctx.cluster.vpc}"

  mock_outputs = {
    azs             = ["us-east-1a", "us-east-1b"]
    node_subnet_ids = ["subnet-00000000000000003", "subnet-00000000000000004"]
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

dependency "eks" {
  config_path = "${local.ctx.cluster_dir}/eks"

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
        args        = ["eks", "get-token", "--cluster-name", "${dependency.eks.outputs.cluster_name}", "--region", "${local.ctx.region.aws_region}"]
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

inputs = {
  cluster_name            = dependency.eks.outputs.cluster_name
  dedicated_system_nodes  = dependency.eks.outputs.dedicated_system_nodes
  node_subnet_ids         = dependency.network.outputs.node_subnet_ids
  node_security_group_ids = [dependency.eks.outputs.node_security_group_id]
  zones                   = dependency.network.outputs.azs
  addon_versions          = local.ctx.cluster.addon_versions

  # Default tags come from the provider; Karpenter also needs them for the
  # EC2 instances it launches.
  tags = local.ctx.tags
}
