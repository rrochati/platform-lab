variable "cluster_name" {
  type = string
}

variable "cluster_version" {
  description = "Kubernetes version of the cluster, to pick a compatible add-on version."
  type        = string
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
