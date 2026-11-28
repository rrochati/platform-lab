# IAM roles for add-ons, assumed through EKS Pod Identity.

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
      values   = [var.aws_account_id]
    }
  }
}

# --- EBS CSI driver ---------------------------------------------------------
resource "aws_iam_role" "ebs_csi" {
  count = var.enable_ebs_csi ? 1 : 0

  name               = "${local.cluster_name}-ebs-csi"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  count = var.enable_ebs_csi ? 1 : 0

  role       = aws_iam_role.ebs_csi[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEBSCSIDriverPolicyV2"
}

# --- Fluent Bit -------------------------------------------------------------
resource "aws_cloudwatch_log_group" "containers" {
  count = var.enable_fluent_bit ? 1 : 0

  name              = local.container_log_group
  retention_in_days = var.log_retention_days
}

data "aws_iam_policy_document" "fluent_bit" {
  count = var.enable_fluent_bit ? 1 : 0

  statement {
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogStreams",
    ]
    resources = [
      aws_cloudwatch_log_group.containers[0].arn,
      "${aws_cloudwatch_log_group.containers[0].arn}:*",
    ]
  }
}

resource "aws_iam_role" "fluent_bit" {
  count = var.enable_fluent_bit ? 1 : 0

  name               = "${local.cluster_name}-fluent-bit"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
}

resource "aws_iam_role_policy" "fluent_bit" {
  count = var.enable_fluent_bit ? 1 : 0

  name   = "cloudwatch-logs"
  role   = aws_iam_role.fluent_bit[0].id
  policy = data.aws_iam_policy_document.fluent_bit[0].json
}

# The fluent-bit community add-on doesn't support Pod Identity through the
# add-on API, so associate its service account directly.
resource "aws_eks_pod_identity_association" "fluent_bit" {
  count = var.enable_fluent_bit ? 1 : 0

  cluster_name    = module.eks.cluster_name
  namespace       = "fluent-bit"
  service_account = "fluent-bit"
  role_arn        = aws_iam_role.fluent_bit[0].arn
}
