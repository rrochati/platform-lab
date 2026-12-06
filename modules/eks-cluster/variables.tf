variable "name" {
  description = "EKS cluster name."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes <major>.<minor> for the control plane. null: the newest version in standard support, looked up at plan time (a later plan can then propose a control plane upgrade)."
  type        = string
  default     = null
}

variable "addon_versions" {
  description = "Core add-on versions by add-on name (vpc-cni, eks-pod-identity-agent, kube-proxy, coredns); other keys are ignored. A missing add-on gets the most recent version compatible with kubernetes_version."
  type        = map(string)
  default     = {}
}

variable "vpc_id" {
  type = string
}

variable "control_plane_subnet_ids" {
  description = "Subnets for the control plane ENIs (private subnets)."
  type        = list(string)
}

variable "node_subnet_ids" {
  description = "Subnets for the system node group."
  type        = list(string)
}

variable "endpoint_public_access" {
  description = "Expose the Kubernetes API endpoint publicly."
  type        = bool
  default     = true
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed to reach the public API endpoint."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "node_security_group_tags" {
  description = "Extra tags on the node security group, e.g. Karpenter discovery."
  type        = map(string)
  default     = {}
}

variable "system_node_instance_types" {
  description = "arm64 instance types for the system node group."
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
  description = "Taint the system node group (CriticalAddonsOnly) so only cluster-critical pods run there. Turn on when something else (Karpenter) provides capacity for workloads."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags for all resources."
  type        = map(string)
  default     = {}
}
