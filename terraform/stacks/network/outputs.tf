# Read by the cluster and platform stacks through terraform_remote_state

output "vpc_id" {
  value = module.network.vpc_id
}

output "azs" {
  value = module.network.azs
}

output "private_subnet_ids" {
  value = module.network.private_subnet_ids
}

output "public_subnet_ids" {
  value = module.network.public_subnet_ids
}

output "node_subnet_ids" {
  value = module.network.node_subnet_ids
}

output "nat_gateway_enabled" {
  value = module.network.nat_gateway_enabled
}
