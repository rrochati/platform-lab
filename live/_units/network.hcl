# Network unit: one VPC, named after its directory.
# Included by live/<account>/<region>/<env>/network/<vpc>/terragrunt.hcl,
# with the VPC's settings in env.hcl under vpcs.<vpc>.

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/live/context.hcl").locals

  vpc_key = basename(local.ctx.unit_path)
  vpc     = local.ctx.env.vpcs[local.vpc_key]
}

terraform {
  source = "${local.ctx.module_prefix}network${local.ctx.module_suffix}"
}

inputs = {
  name = "${local.ctx.name_prefix}-${local.vpc_key}"
  cidr = local.vpc.cidr
  azs  = local.ctx.region.azs

  enable_public_subnets = local.vpc.enable_public_subnets
  enable_nat_gateway    = local.vpc.enable_nat_gateway
  single_nat_gateway    = local.vpc.single_nat_gateway
}
