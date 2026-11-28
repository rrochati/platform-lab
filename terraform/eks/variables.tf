variable "aws_account_id" {
  description = "AWS account ID to deploy into (provider refuses any other account)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a 12-digit AWS account ID."
  }
}

variable "aws_region" {
  description = "AWS region for the EKS cluster."
  type        = string
}

variable "project" {
  description = "Project name used for naming and tagging."
  type        = string
  default     = "platform-lab"
}

variable "environment" {
  description = "Environment name (e.g. dev, staging, prod)."
  type        = string
  default     = "dev"
}

variable "cluster_name" {
  description = "EKS cluster name. Defaults to <project>-<environment>."
  type        = string
  default     = null
}

variable "kubernetes_version" {
  description = "Kubernetes minor version for the EKS control plane."
  type        = string
  default     = "1.36"
}

variable "vpc_cidr" {
  description = "CIDR block for the cluster VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "enable_nat_gateway" {
  description = "NAT gateway for private-subnet egress (~$33/month + data). When off, nodes run in the public subnets with public IPs instead."
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "Use one shared NAT gateway (cheaper) instead of one per AZ (HA)."
  type        = bool
  default     = true
}

variable "endpoint_public_access" {
  description = "Expose the Kubernetes API endpoint publicly."
  type        = bool
  default     = true
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed to reach the public API endpoint. Restrict this to your IP."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "log_retention_days" {
  description = "Retention for the container log group in CloudWatch Logs."
  type        = number
  default     = 7
}

variable "availability_zones" {
  description = "AZs for subnets, Karpenter nodes and the app spread."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]

  validation {
    condition     = length(var.availability_zones) >= 2
    error_message = "EKS needs subnets in at least 2 availability zones."
  }
}

# --- System node group (Karpenter controller, CoreDNS, EBS CSI controller) ---

variable "system_node_instance_types" {
  description = "arm64 instance types for the static system node group."
  type        = list(string)
  default     = ["t4g.medium"]
}

variable "system_node_min_size" {
  type    = number
  default = 1
}

variable "system_node_max_size" {
  type    = number
  default = 2
}

variable "system_node_desired_size" {
  type    = number
  default = 1
}

# --- Karpenter -------------------------------------------------------------

variable "karpenter_version" {
  description = "Karpenter Helm chart version (1.14.x is the LTS line supporting Kubernetes 1.36)."
  type        = string
  default     = "1.14.3"
}

variable "karpenter_capacity_types" {
  description = "Capacity types Karpenter may launch. With both, it prefers Spot."
  type        = list(string)
  default     = ["spot", "on-demand"]

  validation {
    condition     = alltrue([for c in var.karpenter_capacity_types : contains(["spot", "on-demand"], c)])
    error_message = "Allowed values: spot, on-demand."
  }
}

variable "karpenter_max_instance_cpu" {
  description = "Largest instance size (vCPU) Karpenter may pick."
  type        = number
  default     = 4
}

variable "karpenter_cpu_limit" {
  description = "Total vCPU across all Karpenter nodes (cost guard)."
  type        = number
  default     = 8
}

# --- Optional add-ons --------------------------------------------------------
# Core add-ons (vpc-cni, kube-proxy, coredns, eks-pod-identity-agent) always
# run. These can be switched off to cut cost and load; flip and re-apply.

variable "enable_ebs_csi" {
  description = "EBS CSI driver + default gp3 StorageClass. Needed for PVCs (the pyapp demo)."
  type        = bool
  default     = false
}

variable "enable_fluent_bit" {
  description = "Fluent Bit shipping container logs to CloudWatch Logs (billed per GB ingested)."
  type        = bool
  default     = false
}

variable "enable_karpenter" {
  description = "Karpenter autoscaling. When off, the system node group is untainted so workloads run on it."
  type        = bool
  default     = false
}
