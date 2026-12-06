# EBS CSI driver (EKS add-on, credentials via EKS Pod Identity) and a gp3
# StorageClass. EKS no longer ships a default StorageClass on new clusters.

data "aws_caller_identity" "current" {}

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

resource "aws_iam_role" "ebs_csi" {
  name               = "${var.cluster_name}-ebs-csi"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEBSCSIDriverPolicyV2"
}

# The add-on's most recent version for the cluster's Kubernetes version, when
# none is set
data "aws_eks_cluster" "this" {
  count = var.addon_version == null ? 1 : 0

  name = var.cluster_name
}

data "aws_eks_addon_version" "latest" {
  count = var.addon_version == null ? 1 : 0

  addon_name         = "aws-ebs-csi-driver"
  kubernetes_version = data.aws_eks_cluster.this[0].version
  most_recent        = true
}

resource "aws_eks_addon" "ebs_csi" {
  cluster_name  = var.cluster_name
  addon_name    = "aws-ebs-csi-driver"
  addon_version = var.addon_version != null ? var.addon_version : data.aws_eks_addon_version.latest[0].version

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  # Removing the add-on also deletes its workloads
  preserve = false

  pod_identity_association {
    role_arn        = aws_iam_role.ebs_csi.arn
    service_account = "ebs-csi-controller-sa"
  }

  tags = var.tags

  depends_on = [aws_iam_role_policy_attachment.ebs_csi]
}

resource "kubernetes_storage_class_v1" "gp3" {
  metadata {
    name = "gp3"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = tostring(var.default_storage_class)
    }
  }

  storage_provisioner = "ebs.csi.aws.com"
  # Volume is created in the zone where the pod gets scheduled
  volume_binding_mode    = "WaitForFirstConsumer"
  reclaim_policy         = "Delete"
  allow_volume_expansion = true

  parameters = {
    type      = "gp3"
    encrypted = "true"
  }

  depends_on = [aws_eks_addon.ebs_csi]
}
