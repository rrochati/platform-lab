# Creates this account's state bucket. _global holds what has no region of its own. It keeps LOCAL state (terraform.tfstate
# next to this file, gitignored) because it creates the backend every other
# unit uses, so it doesn't include root.hcl. Apply once per account.

locals {
  common        = read_terragrunt_config(find_in_parent_folders("common.hcl")).locals
  account       = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  account_local = read_terragrunt_config(find_in_parent_folders("account.local.hcl")).locals
}

# The bucket holds every unit's state; run-all destroy must never touch it
prevent_destroy = true

terraform {
  source = "${get_repo_root()}/modules//state-backend"
}

generate "backend" {
  path      = "backend.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    terraform {
      backend "local" {
        path = "${get_terragrunt_dir()}/terraform.tfstate"
      }
    }
  EOF
}

generate "provider_aws" {
  path      = "provider_aws.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    provider "aws" {
      region              = "${local.account.state_region}"
      allowed_account_ids = ["${local.account_local.aws_account_id}"]

      default_tags {
        tags = {
          Project   = "${local.common.project}"
          ManagedBy = "terraform"
          Stack     = "bootstrap"
        }
      }
    }
  EOF
}

inputs = {
  aws_account_id = local.account_local.aws_account_id
  aws_region     = local.account.state_region
  project        = local.common.project
}
