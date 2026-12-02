# VPC with one public and one private subnet per AZ, and an optional NAT
# gateway. Without NAT, private subnets have no internet egress, so nodes go
# in the public subnets (with public IPs) to pull images and reach AWS APIs.

locals {
  # /20 private subnets for nodes and pods, /24 public subnets for load balancers
  private_subnets = [for i, _ in var.azs : cidrsubnet(var.cidr, 4, i)]
  public_subnets  = [for i, _ in var.azs : cidrsubnet(var.cidr, 8, i + 48)]
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = var.name
  cidr = var.cidr
  azs  = var.azs

  private_subnets = local.private_subnets
  public_subnets  = local.public_subnets

  enable_nat_gateway     = var.enable_nat_gateway
  single_nat_gateway     = var.single_nat_gateway
  one_nat_gateway_per_az = !var.single_nat_gateway

  map_public_ip_on_launch = !var.enable_nat_gateway

  enable_dns_hostnames = true
  enable_dns_support   = true

  # node_subnet_tags (e.g. Karpenter discovery) go wherever the nodes run
  public_subnet_tags = merge(
    { "kubernetes.io/role/elb" = 1 },
    var.enable_nat_gateway ? {} : var.node_subnet_tags,
  )

  private_subnet_tags = merge(
    { "kubernetes.io/role/internal-elb" = 1 },
    var.enable_nat_gateway ? var.node_subnet_tags : {},
  )

  tags = var.tags
}
