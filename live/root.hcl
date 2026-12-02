# Included by every unit (except <account>/_global/bootstrap, which creates
# the state bucket and keeps local state). Generates the S3 backend, whose key
# is the unit's path, and the AWS provider for the unit's account and region.

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/live/context.hcl").locals
}

terraform_version_constraint  = ">= 1.10"
terragrunt_version_constraint = ">= 0.58"

generate "backend" {
  path      = "backend.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    terraform {
      backend "s3" {
        bucket       = "${local.ctx.state_bucket}"
        key          = "${local.ctx.unit_path}/terraform.tfstate"
        region       = "${local.ctx.account.state_region}"
        encrypt      = true
        use_lockfile = true
      }
    }
  EOF
}

generate "provider_aws" {
  path      = "provider_aws.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    provider "aws" {
      region              = "${local.ctx.region.aws_region}"
      allowed_account_ids = ["${local.ctx.account_local.account_id}"]

      default_tags {
        tags = ${jsonencode(local.ctx.tags)}
      }
    }
  EOF
}
