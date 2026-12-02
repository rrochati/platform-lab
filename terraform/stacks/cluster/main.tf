# Stack 2 of 3: EKS control plane, core add-ons, system node group.
# Reads the network stack's outputs; apply network first.

locals {
  stack = "cluster"
}

data "terraform_remote_state" "network" {
  backend = "s3"
  config = {
    bucket = local.state_bucket
    key    = "network/terraform.tfstate"
    region = var.aws_region
  }
}

locals {
  network = data.terraform_remote_state.network.outputs
}

module "eks_cluster" {
  source = "../../modules/eks-cluster"

  name               = local.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id                   = local.network.vpc_id
  control_plane_subnet_ids = local.network.private_subnet_ids
  node_subnet_ids          = local.network.node_subnet_ids

  endpoint_public_access       = var.endpoint_public_access
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs

  node_security_group_tags = local.karpenter_discovery_tag

  system_node_instance_types = var.system_node_instance_types
  system_node_min_size       = var.system_node_min_size
  system_node_max_size       = var.system_node_max_size
  system_node_desired_size   = var.system_node_desired_size
  dedicated_system_nodes     = var.dedicated_system_nodes
}
