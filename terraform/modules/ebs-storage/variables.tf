variable "cluster_name" {
  type = string
}

variable "cluster_version" {
  description = "Kubernetes version of the cluster, to pick a compatible add-on version."
  type        = string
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
