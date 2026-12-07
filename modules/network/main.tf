# VPC with one private subnet per AZ and, optionally, one public subnet per
# AZ plus an internet gateway and NAT gateway.
#
# - Public subnets on, NAT off: nodes go in the public subnets (with public
#   IPs) to pull images and reach AWS APIs.
# - Public subnets on, NAT on: nodes go in the private subnets.
# - Public subnets off: no internet gateway, no NAT, no route to the internet.
#   Everything runs in the private subnets.

locals {
  # NAT needs a public subnet to live in
  nat = var.enable_public_subnets && var.enable_nat_gateway

  # /20 private subnets for nodes and pods, /24 public subnets for load balancers
  private_subnets = [for i, _ in var.azs : cidrsubnet(var.cidr, 4, i)]
  public_subnets  = var.enable_public_subnets ? [for i, _ in var.azs : cidrsubnet(var.cidr, 8, i + 48)] : []

  # node_subnet_tags (e.g. Karpenter discovery) go wherever the nodes run
  nodes_in_public = var.enable_public_subnets && !local.nat
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = var.name
  cidr = var.cidr
  azs  = var.azs

  private_subnets = local.private_subnets
  public_subnets  = local.public_subnets

  # The internet gateway is only created when there are public subnets
  create_igw = var.enable_public_subnets

  enable_nat_gateway     = local.nat
  single_nat_gateway     = var.single_nat_gateway
  one_nat_gateway_per_az = !var.single_nat_gateway

  map_public_ip_on_launch = local.nodes_in_public

  enable_dns_hostnames = true
  enable_dns_support   = true

  public_subnet_tags = merge(
    { "kubernetes.io/role/elb" = 1 },
    local.nodes_in_public ? var.node_subnet_tags : {},
  )

  private_subnet_tags = merge(
    { "kubernetes.io/role/internal-elb" = 1 },
    local.nodes_in_public ? {} : var.node_subnet_tags,
  )

  tags = var.tags
}

# S3 gateway endpoint: free, keeps S3 traffic (app buckets, ECR image layers)
# inside the AWS network, and lets bucket policies require it with
# aws:SourceVpce. Attached to every route table, public ones included, since
# nodes run in the public subnets when there is no NAT. The endpoint policy
# stays at its default (full access): ECR serves image layers from AWS-owned
# buckets, so a stricter policy would break image pulls.
resource "aws_vpc_endpoint" "s3" {
  count = var.enable_s3_gateway_endpoint ? 1 : 0

  vpc_id            = module.vpc.vpc_id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat(module.vpc.private_route_table_ids, module.vpc.public_route_table_ids)

  tags = merge(var.tags, { Name = "${var.name}-s3" })
}

data "aws_region" "current" {}
