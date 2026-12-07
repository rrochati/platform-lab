variable "name" {
  description = "Bucket name: globally unique, 3-63 characters, lowercase letters, digits, hyphens."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.name))
    error_message = "Use 3-63 lowercase letters, digits and hyphens, starting and ending with a letter or digit."
  }
}

variable "versioning" {
  description = "Keep previous versions of overwritten and deleted objects."
  type        = bool
  default     = true
}

variable "noncurrent_version_days" {
  description = "Days a previous object version is kept (versioning on)."
  type        = number
  default     = 30
}

variable "expire_prefixes" {
  description = "Prefixes whose objects expire after a number of days, e.g. { \"tmp/\" = 1 }. Prefixes end with \"/\"."
  type        = map(number)
  default     = {}

  validation {
    condition     = alltrue([for p, d in var.expire_prefixes : endswith(p, "/") && d >= 1])
    error_message = "Each prefix must end with \"/\" and expire after at least 1 day."
  }
}

variable "intelligent_tiering" {
  description = "Move every object to S3 Intelligent-Tiering (cheaper for large, rarely read objects; small monitoring fee per object)."
  type        = bool
  default     = false
}

variable "force_destroy" {
  description = "Allow destroy to delete the bucket with its objects. Keep false outside lab environments."
  type        = bool
  default     = false
}

variable "tags" {
  type    = map(string)
  default = {}
}
