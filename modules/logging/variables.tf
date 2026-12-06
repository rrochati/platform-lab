variable "cluster_name" {
  type = string
}

variable "addon_version" {
  description = "fluent-bit add-on version. null: the most recent version compatible with the cluster's Kubernetes version."
  type        = string
  default     = null
}

variable "log_retention_days" {
  description = "Retention for the container log group (CloudWatch Logs is billed per GB ingested and stored)."
  type        = number
  default     = 7
}

variable "tags" {
  description = "Tags for AWS resources."
  type        = map(string)
  default     = {}
}
