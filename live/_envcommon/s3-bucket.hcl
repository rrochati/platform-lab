# ---------------------------------------------------------------------------------------------------------------------
# COMMON TERRAGRUNT CONFIGURATION: s3-bucket
# A private application bucket, named after its unit's directory: <env>/storage/<bucket>/. Name it after the data
# (e.g. media), not after an application: several workloads can share it, each with its own access. It lives outside
# clusters/ on purpose: destroying or rebuilding a cluster never touches the data, and writers and readers can run on
# different clusters. Merged into each unit's terragrunt.hcl via an include block, which sets terraform.source.
# ---------------------------------------------------------------------------------------------------------------------

locals {
  # Automatically load the variables of the levels this component needs
  common_vars        = read_terragrunt_config(find_in_parent_folders("common.hcl"))
  account_local_vars = read_terragrunt_config(find_in_parent_folders("account.local.hcl")) # gitignored
  region_vars        = read_terragrunt_config(find_in_parent_folders("region.hcl"))
  environment_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))

  # Bucket names are global across all AWS accounts: account ID and region make them unique,
  # e.g. platform-lab-dev-media-123456789012-us-east-1
  bucket_key = basename(get_terragrunt_dir())
  bucket_name = join("-", [
    local.common_vars.locals.project,
    local.environment_vars.locals.environment,
    local.bucket_key,
    local.account_local_vars.locals.aws_account_id,
    local.region_vars.locals.aws_region,
  ])

  # Expose the module source so each environment can pick its version (see _envcommon/network.hcl)
  base_source_url  = "git::${local.common_vars.locals.modules_repo}//modules/s3-bucket"
  local_source_url = "${get_repo_root()}/modules//s3-bucket"
}

# ---------------------------------------------------------------------------------------------------------------------
# MODULE PARAMETERS
# Secure defaults live in the module; a unit overrides versioning, retention or force_destroy in its own inputs.
# ---------------------------------------------------------------------------------------------------------------------
inputs = {
  name = local.bucket_name
}
