variable "cluster_name" {
  type = string
}

variable "subnet_ids" {
  description = "Subnets Karpenter launches nodes into."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) > 0
    error_message = "subnet_ids must not be empty."
  }
}

variable "security_group_ids" {
  description = "Security groups attached to Karpenter nodes (the cluster's node security group)."
  type        = list(string)

  validation {
    condition     = length(var.security_group_ids) > 0
    error_message = "security_group_ids must not be empty."
  }
}

variable "zones" {
  description = "AZs Karpenter may launch nodes in."
  type        = list(string)
}

variable "chart_version" {
  description = "Karpenter Helm chart version (1.14.x is the LTS line supporting Kubernetes 1.36)."
  type        = string
  default     = "1.14.3"
}

variable "capacity_types" {
  description = "Capacity types Karpenter may launch. With both, it prefers Spot."
  type        = list(string)
  default     = ["spot", "on-demand"]

  validation {
    condition     = alltrue([for c in var.capacity_types : contains(["spot", "on-demand"], c)])
    error_message = "Allowed values: spot, on-demand."
  }
}

variable "max_instance_cpu" {
  description = "Largest instance size (vCPU) Karpenter may pick."
  type        = number
  default     = 4
}

variable "cpu_limit" {
  description = "Total vCPU across all Karpenter nodes (cost guard)."
  type        = number
  default     = 8
}

variable "tags" {
  description = "Tags for AWS resources and the EC2 instances Karpenter launches."
  type        = map(string)
  default     = {}
}
