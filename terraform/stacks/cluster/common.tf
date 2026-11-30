# Identical in every stack (network, cluster, platform); values come from
# ../common.tfvars. Edit all three copies together.

variable "aws_account_id" {
  description = "AWS account ID to deploy into (provider refuses any other account)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a 12-digit AWS account ID."
  }
}

variable "aws_region" {
  description = "AWS region."
  type        = string
}

variable "project" {
  description = "Project name used for naming and tagging."
  type        = string
  default     = "platform-lab"
}

variable "environment" {
  description = "Environment name (e.g. dev, staging, prod)."
  type        = string
  default     = "dev"
}

variable "cluster_name" {
  description = "EKS cluster name. Defaults to <project>-<environment>."
  type        = string
  default     = null
}

variable "state_bucket" {
  description = "S3 bucket holding the stacks' state. Defaults to the name terraform/bootstrap creates."
  type        = string
  default     = null
}

locals {
  cluster_name = coalesce(var.cluster_name, "${var.project}-${var.environment}")
  state_bucket = coalesce(var.state_bucket, "${var.project}-tfstate-${var.aws_account_id}-${var.aws_region}")

  # Subnets and the node security group carry this tag; Karpenter launches
  # nodes wherever it finds it.
  karpenter_discovery_tag = { "karpenter.sh/discovery" = local.cluster_name }

  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
    Stack       = local.stack
  }
}

provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = local.tags
  }
}
