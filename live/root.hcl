# ---------------------------------------------------------------------------------------------------------------------
# ROOT TERRAGRUNT CONFIGURATION
# Included by every unit (except <account>/_global/bootstrap, which creates the state bucket and keeps local state).
# Generates the S3 backend, whose key is the unit's path, and the AWS provider for the unit's account and region.
# Layout follows https://github.com/gruntwork-io/terragrunt-infrastructure-live-example
# ---------------------------------------------------------------------------------------------------------------------

locals {
  # Automatically load the variables of every level above the unit
  common_vars        = read_terragrunt_config(find_in_parent_folders("common.hcl"))
  account_vars       = read_terragrunt_config(find_in_parent_folders("account.hcl"))
  account_local_vars = read_terragrunt_config(find_in_parent_folders("account.local.hcl")) # gitignored
  region_vars        = read_terragrunt_config(find_in_parent_folders("region.hcl"))
  environment_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))

  # Only units under <env>/clusters/<cluster>/ have a cluster.hcl
  cluster_vars = read_terragrunt_config(find_in_parent_folders("cluster.hcl", "no-cluster.hcl"), { locals = null })

  # Extract the variables we need for easy access
  project      = local.common_vars.locals.project
  account_id   = local.account_local_vars.locals.aws_account_id
  state_region = local.account_vars.locals.state_region
  aws_region   = local.region_vars.locals.aws_region
  environment  = local.environment_vars.locals.environment
  cluster_name = local.cluster_vars.locals == null ? null : "${local.project}-${local.environment}-${local.cluster_vars.locals.cluster}"

  # One state bucket per account, created by <account>/_global/bootstrap
  state_bucket = "${local.project}-tfstate-${local.account_id}-${local.state_region}"

  # Keep in step with the tags in _envcommon/platform.hcl (Karpenter's EC2 instances)
  tags = merge(
    {
      Project       = local.project
      Environment   = local.environment
      ManagedBy     = "terragrunt"
      TerraformPath = trimprefix(get_terragrunt_dir(), "${get_repo_root()}/")
    },
    local.cluster_name == null ? {} : { Cluster = local.cluster_name },
  )
}

terraform_version_constraint  = ">= 1.10"
terragrunt_version_constraint = ">= 0.58"

# Configure the S3 backend. The key is the unit's path below live/, e.g. lab/us-east-1/dev/network/internal.
# A generate block rather than remote_state: use_lockfile (S3-native locking, no DynamoDB table).
generate "backend" {
  path      = "backend.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    terraform {
      backend "s3" {
        bucket       = "${local.state_bucket}"
        key          = "${path_relative_to_include()}/terraform.tfstate"
        region       = "${local.state_region}"
        encrypt      = true
        use_lockfile = true
      }
    }
  EOF
}

# Generate an AWS provider block. Only this account may be operated on.
generate "provider_aws" {
  path      = "provider_aws.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    provider "aws" {
      region              = "${local.aws_region}"
      allowed_account_ids = ["${local.account_id}"]

      default_tags {
        tags = ${jsonencode(local.tags)}
      }
    }
  EOF
}
