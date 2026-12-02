locals {
  environment = "dev"

  # dev iterates on the modules in this checkout. Other environments pin a
  # release, e.g. modules_version = "modules-v1.0.0" (docs/releases.md).
  modules_version = "local"

  vpc_cidr = "10.0.0.0/16"

  # Cost switch: without NAT, nodes run in the public subnets with public
  # IPs. After changing it, apply the network and then every cluster's eks
  # unit (the system node group moves subnets).
  enable_nat_gateway = false
  single_nat_gateway = true
}
