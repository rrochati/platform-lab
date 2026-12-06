variable "name" {
  description = "Name of the VPC and prefix for its resources."
  type        = string
}

variable "cidr" {
  description = "CIDR block for the VPC. Needs room for /20 private subnets (a /16 fits 16)."
  type        = string
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "Availability zones; one private subnet each, plus one public subnet when enabled."
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2
    error_message = "EKS needs subnets in at least 2 availability zones."
  }
}

variable "enable_public_subnets" {
  description = "Public subnets and an internet gateway. Off: private subnets only, no route to the internet (and no NAT)."
  type        = bool
  default     = true
}

variable "enable_nat_gateway" {
  description = "NAT gateway for private-subnet egress (~$33/month + data). When off, nodes belong in the public subnets. Ignored without public subnets."
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "One shared NAT gateway (cheaper) instead of one per AZ (HA)."
  type        = bool
  default     = true
}

variable "node_subnet_tags" {
  description = "Extra tags for the subnets nodes run in (private with NAT, public without), e.g. Karpenter discovery."
  type        = map(string)
  default     = {}
}

variable "tags" {
  description = "Tags for all resources."
  type        = map(string)
  default     = {}
}

variable "enable_s3_gateway_endpoint" {
  description = "S3 gateway VPC endpoint on every route table (no hourly or data charge)."
  type        = bool
  default     = false
}
