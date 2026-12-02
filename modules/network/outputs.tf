output "vpc_id" {
  value = module.vpc.vpc_id
}

output "azs" {
  value = var.azs
}

output "private_subnet_ids" {
  value = module.vpc.private_subnets
}

output "public_subnet_ids" {
  value = module.vpc.public_subnets
}

output "node_subnet_ids" {
  description = "Where nodes should run: private subnets with NAT, public subnets without."
  value       = var.enable_nat_gateway ? module.vpc.private_subnets : module.vpc.public_subnets
}

output "nat_gateway_enabled" {
  value = var.enable_nat_gateway
}
