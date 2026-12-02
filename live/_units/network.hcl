# Network unit: one VPC per environment and region, shared by its clusters.
# Included by live/<account>/<region>/<env>/network/terragrunt.hcl.

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/live/context.hcl").locals
}

terraform {
  source = "${local.ctx.module_prefix}network${local.ctx.module_suffix}"
}

inputs = {
  name = local.ctx.name_prefix
  cidr = local.ctx.env.vpc_cidr
  azs  = local.ctx.region.azs

  enable_nat_gateway = local.ctx.env.enable_nat_gateway
  single_nat_gateway = local.ctx.env.single_nat_gateway
}
