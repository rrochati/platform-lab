variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "AZs for subnets; the platform stack also gives them to Karpenter."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

variable "enable_nat_gateway" {
  description = "NAT gateway for private-subnet egress (~$33/month + data). When off, nodes run in the public subnets with public IPs. Apply the cluster stack after changing it."
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "One shared NAT gateway (cheaper) instead of one per AZ (HA)."
  type        = bool
  default     = true
}
