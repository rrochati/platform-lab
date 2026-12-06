# Fluent Bit (EKS community add-on) shipping container logs to CloudWatch Logs.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  log_group_name = "/aws/eks/${var.cluster_name}/containers"
  namespace      = "fluent-bit"
  sa_name        = "fluent-bit"
}

resource "aws_cloudwatch_log_group" "containers" {
  name              = local.log_group_name
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

data "aws_iam_policy_document" "pod_identity_trust" {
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
  }
}

data "aws_iam_policy_document" "cloudwatch_logs" {
  statement {
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogStreams",
    ]
    resources = [
      aws_cloudwatch_log_group.containers.arn,
      "${aws_cloudwatch_log_group.containers.arn}:*",
    ]
  }
}

resource "aws_iam_role" "fluent_bit" {
  name               = "${var.cluster_name}-fluent-bit"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
  tags               = var.tags
}

resource "aws_iam_role_policy" "fluent_bit" {
  name   = "cloudwatch-logs"
  role   = aws_iam_role.fluent_bit.id
  policy = data.aws_iam_policy_document.cloudwatch_logs.json
}

# The community add-on doesn't accept pod_identity_association through the
# add-on API, so associate its service account directly.
resource "aws_eks_pod_identity_association" "fluent_bit" {
  cluster_name    = var.cluster_name
  namespace       = local.namespace
  service_account = local.sa_name
  role_arn        = aws_iam_role.fluent_bit.arn
  tags            = var.tags
}

# The add-on's most recent version for the cluster's Kubernetes version, when
# none is set
data "aws_eks_cluster" "this" {
  count = var.addon_version == null ? 1 : 0

  name = var.cluster_name
}

data "aws_eks_addon_version" "latest" {
  count = var.addon_version == null ? 1 : 0

  addon_name         = "fluent-bit"
  kubernetes_version = data.aws_eks_cluster.this[0].version
  most_recent        = true
}

resource "aws_eks_addon" "fluent_bit" {
  cluster_name  = var.cluster_name
  addon_name    = "fluent-bit"
  addon_version = var.addon_version != null ? var.addon_version : data.aws_eks_addon_version.latest[0].version

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  # Removing the add-on also deletes its workloads
  preserve = false

  configuration_values = jsonencode({
    # Every node, the tainted system node group included (Karpenter and the
    # prescaling stack log there). The add-on's schema advertises this as
    # its default, but the deployed DaemonSet ships without tolerations.
    tolerations = [{
      operator = "Exists"
      effect   = "NoSchedule"
    }]
    resources = {
      requests = { cpu = "50m", memory = "64Mi" }
      limits   = { memory = "128Mi" }
    }
    config = {
      outputs = <<-EOT
        [OUTPUT]
            Name              cloudwatch_logs
            Match             kube.*
            region            ${data.aws_region.current.region}
            log_group_name    ${local.log_group_name}
            log_stream_prefix pod-
            auto_create_group Off
      EOT
    }
  })

  tags = var.tags

  # Credentials and destination must exist before the pods start
  depends_on = [aws_eks_pod_identity_association.fluent_bit, aws_iam_role_policy.fluent_bit]
}
