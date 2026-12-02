variable "cluster_name" {
  type = string
}

variable "addon_version" {
  description = "fluent-bit add-on version (pinned; compatible with Kubernetes 1.36)."
  type        = string
  default     = "v5.2.0-eksbuild.1"
  nullable    = false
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
