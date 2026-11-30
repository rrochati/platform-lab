variable "kubernetes_version" {
  description = "Kubernetes minor version for the EKS control plane."
  type        = string
  default     = "1.36"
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

variable "dedicated_system_nodes" {
  description = "Taint the system node group so only cluster-critical pods run there. Turn on together with enable_karpenter in the platform stack; otherwise workloads have nowhere to run."
  type        = bool
  default     = false
}
