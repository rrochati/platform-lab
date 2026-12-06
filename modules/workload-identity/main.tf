# AWS permissions for one Kubernetes workload (namespace + service account),
# through EKS Pod Identity: an IAM role only that service account can assume,
# with least-privilege S3 access, plus the pod identity association. No access
# keys in Kubernetes secrets.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

data "aws_eks_cluster" "this" {
  name = var.cluster_name
}

locals {
  role_name = coalesce(var.role_name, "${var.cluster_name}-${var.namespace}-${var.service_account}")

  read_actions  = ["s3:GetObject", "s3:GetObjectVersion"]
  write_actions = ["s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"]

  s3 = [for b in var.s3_buckets : merge(b, {
    can_read  = contains(["read", "read-write"], b.access)
    can_write = contains(["write", "read-write"], b.access)
  })]
}

# Trust: only EKS Pod Identity, only for this account and this cluster
# (aws:SourceArn), so another cluster's associations can't use the role.
# Which service account gets it is set by the association below.
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [data.aws_eks_cluster.this.arn]
    }
  }
}

resource "aws_iam_role" "this" {
  name                 = local.role_name
  description          = "Pod Identity: ${var.namespace}/${var.service_account} on ${var.cluster_name}"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600
  tags                 = var.tags
}

# One statement set per bucket: list within the prefix, then read and/or
# write objects under it. An empty prefix means the whole bucket.
data "aws_iam_policy_document" "s3" {
  count = length(local.s3) > 0 ? 1 : 0

  dynamic "statement" {
    for_each = local.s3
    content {
      sid       = "List${statement.key}"
      actions   = ["s3:ListBucket"]
      resources = [statement.value.arn]

      dynamic "condition" {
        for_each = statement.value.prefix == "" ? [] : [1]
        content {
          test     = "StringLike"
          variable = "s3:prefix"
          values   = [statement.value.prefix, "${statement.value.prefix}*"]
        }
      }
    }
  }

  dynamic "statement" {
    for_each = { for i, b in local.s3 : i => b if b.can_read }
    content {
      sid       = "Read${statement.key}"
      actions   = local.read_actions
      resources = ["${statement.value.arn}/${statement.value.prefix}*"]
    }
  }

  dynamic "statement" {
    for_each = { for i, b in local.s3 : i => b if b.can_write }
    content {
      sid       = "Write${statement.key}"
      actions   = local.write_actions
      resources = ["${statement.value.arn}/${statement.value.prefix}*"]
    }
  }
}

resource "aws_iam_role_policy" "s3" {
  count = length(local.s3) > 0 ? 1 : 0

  name   = "s3"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.s3[0].json
}

# Anything beyond S3 (SQS, Secrets Manager, ...): a policy document from the caller
resource "aws_iam_role_policy" "extra" {
  count = var.extra_policy_json == null ? 0 : 1

  name   = "extra"
  role   = aws_iam_role.this.id
  policy = var.extra_policy_json
}

resource "aws_eks_pod_identity_association" "this" {
  cluster_name    = var.cluster_name
  namespace       = var.namespace
  service_account = var.service_account
  role_arn        = aws_iam_role.this.arn
  tags            = var.tags
}
