# Stack 1 of 3: VPC, subnets, NAT gateway.

locals {
  stack = "network"
}

module "network" {
  source = "../../modules/network"

  name = "${local.cluster_name}-vpc"
  cidr = var.vpc_cidr
  azs  = var.availability_zones

  enable_nat_gateway = var.enable_nat_gateway
  single_nat_gateway = var.single_nat_gateway

  node_subnet_tags = local.karpenter_discovery_tag
}
