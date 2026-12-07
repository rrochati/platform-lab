variable "cluster_name" {
  type = string
}

variable "namespace" {
  description = "Kubernetes namespace of the workload."
  type        = string
}

variable "service_account" {
  description = "Kubernetes service account the workload's pods run as. It doesn't need to exist yet."
  type        = string
}

variable "role_name" {
  description = "IAM role name. null: <cluster>-<namespace>-<service account> (at most 64 characters)."
  type        = string
  default     = null
}

variable "s3_buckets" {
  description = <<-EOT
    S3 access, one entry per bucket:
      arn    - bucket ARN
      prefix - key prefix the workload is limited to, e.g. "published/" ("" = whole bucket)
      access - "read", "write" or "read-write"
  EOT
  type = list(object({
    arn    = string
    prefix = optional(string, "")
    access = optional(string, "read")
  }))
  default = []

  validation {
    condition     = alltrue([for b in var.s3_buckets : contains(["read", "write", "read-write"], b.access)])
    error_message = "access must be \"read\", \"write\" or \"read-write\"."
  }

  validation {
    condition     = alltrue([for b in var.s3_buckets : b.prefix == "" || endswith(b.prefix, "/")])
    error_message = "A prefix must end with \"/\" (e.g. \"published/\"), so \"published\" doesn't also match \"published-old/\"."
  }
}

variable "extra_policy_json" {
  description = "Optional extra inline policy (JSON) for permissions beyond S3."
  type        = string
  default     = null
}

variable "tags" {
  type    = map(string)
  default = {}
}
