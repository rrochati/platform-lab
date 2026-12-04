locals {
  environment = "dev"

  # dev iterates on the modules in this checkout. Other environments pin a
  # release, e.g. modules_version = "modules-v1.0.0" (docs/releases.md).
  modules_version = "local"

  # One unit per VPC under network/<name>/. CIDRs must not overlap, so the
  # VPCs can be peered or attached to a transit gateway later.
  #
  # enable_nat_gateway is a cost switch: without NAT, nodes run in the public
  # subnets with public IPs. After changing it, apply the VPC and then every
  # cluster's eks unit (the system node group moves subnets).
  vpcs = {
    # Workloads: the EKS clusters run here (cluster.hcl picks the VPC)
    internal = {
      cidr                  = "10.0.0.0/16"
      enable_public_subnets = true
      enable_nat_gateway    = false
      single_nat_gateway    = true
    }

    # Edge VPC, in name only for now: private subnets, no internet gateway,
    # no NAT, no connection to the internal VPC
    external = {
      cidr                  = "10.1.0.0/16"
      enable_public_subnets = false
      enable_nat_gateway    = false
      single_nat_gateway    = true
    }
  }
}
