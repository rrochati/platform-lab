variable "cluster_name" {
  type = string
}

variable "addon_version" {
  description = "aws-ebs-csi-driver add-on version (pinned; compatible with Kubernetes 1.36)."
  type        = string
  default     = "v1.69.0-eksbuild.1"
  nullable    = false
}

variable "default_storage_class" {
  description = "Make gp3 the cluster's default StorageClass."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags for AWS resources."
  type        = map(string)
  default     = {}
}
