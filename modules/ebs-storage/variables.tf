variable "cluster_name" {
  type = string
}

variable "addon_version" {
  description = "aws-ebs-csi-driver add-on version. null: the most recent version compatible with the cluster's Kubernetes version."
  type        = string
  default     = null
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
