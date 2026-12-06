output "vpc_id" {
  value = module.vpc.vpc_id
}

output "vpc_cidr" {
  value = module.vpc.vpc_cidr_block
}

output "azs" {
  value = var.azs
}

output "private_subnet_ids" {
  value = module.vpc.private_subnets
}

output "public_subnet_ids" {
  description = "Empty when enable_public_subnets is off."
  value       = module.vpc.public_subnets
}

output "node_subnet_ids" {
  description = "Where nodes should run: public subnets when they exist and there is no NAT, private subnets otherwise."
  value       = local.nodes_in_public ? module.vpc.public_subnets : module.vpc.private_subnets
}

output "internet_access" {
  description = "Whether anything in this VPC can reach the internet (public subnets exist)."
  value       = var.enable_public_subnets
}

output "nat_gateway_enabled" {
  value = local.nat
}

output "s3_gateway_endpoint_id" {
  description = "For aws:SourceVpce conditions in bucket policies. null when the endpoint is off."
  value       = try(aws_vpc_endpoint.s3[0].id, null)
}
