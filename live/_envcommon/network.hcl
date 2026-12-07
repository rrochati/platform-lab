# ---------------------------------------------------------------------------------------------------------------------
# COMMON TERRAGRUNT CONFIGURATION: network
# One VPC, named after its unit's directory: <env>/network/<vpc>/, with its settings in env.hcl under vpcs.<vpc>.
# Merged into each unit's terragrunt.hcl via an include block, which sets terraform.source.
# ---------------------------------------------------------------------------------------------------------------------

locals {
  # Automatically load the variables of the levels this component needs
  common_vars      = read_terragrunt_config(find_in_parent_folders("common.hcl"))
  region_vars      = read_terragrunt_config(find_in_parent_folders("region.hcl"))
  environment_vars = read_terragrunt_config(find_in_parent_folders("env.hcl"))

  # Extract out common variables for reuse
  project = local.common_vars.locals.project
  env     = local.environment_vars.locals.environment
  vpc_key = basename(get_terragrunt_dir())
  vpc     = local.environment_vars.locals.vpcs[local.vpc_key]

  # Expose the module source so each environment can pick its version:
  #   source = include.envcommon.locals.local_source_url                     (modules in this checkout)
  #   source = "${include.envcommon.locals.base_source_url}?ref=modules-v1.0.0"  (a release, docs/releases.md)
  base_source_url  = "git::${local.common_vars.locals.modules_repo}//modules/network"
  local_source_url = "${get_repo_root()}/modules//network"
}

# ---------------------------------------------------------------------------------------------------------------------
# MODULE PARAMETERS
# ---------------------------------------------------------------------------------------------------------------------
inputs = {
  name = "${local.project}-${local.env}-${local.vpc_key}"
  cidr = local.vpc.cidr
  azs  = local.region_vars.locals.azs

  enable_public_subnets = local.vpc.enable_public_subnets
  enable_nat_gateway    = local.vpc.enable_nat_gateway
  single_nat_gateway    = local.vpc.single_nat_gateway

  enable_s3_gateway_endpoint = try(local.vpc.enable_s3_gateway_endpoint, false)
}
