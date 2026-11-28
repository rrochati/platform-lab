# Optional add-ons gained `count`; map existing state to index 0 so an
# already-running cluster isn't torn down and recreated on the next apply.

moved {
  from = aws_iam_role.ebs_csi
  to   = aws_iam_role.ebs_csi[0]
}
moved {
  from = aws_iam_role_policy_attachment.ebs_csi
  to   = aws_iam_role_policy_attachment.ebs_csi[0]
}
moved {
  from = kubernetes_storage_class_v1.gp3
  to   = kubernetes_storage_class_v1.gp3[0]
}

moved {
  from = aws_cloudwatch_log_group.containers
  to   = aws_cloudwatch_log_group.containers[0]
}
moved {
  from = aws_iam_role.fluent_bit
  to   = aws_iam_role.fluent_bit[0]
}
moved {
  from = aws_iam_role_policy.fluent_bit
  to   = aws_iam_role_policy.fluent_bit[0]
}
moved {
  from = aws_eks_pod_identity_association.fluent_bit
  to   = aws_eks_pod_identity_association.fluent_bit[0]
}

moved {
  from = module.karpenter
  to   = module.karpenter[0]
}
moved {
  from = helm_release.karpenter
  to   = helm_release.karpenter[0]
}
moved {
  from = helm_release.karpenter_resources
  to   = helm_release.karpenter_resources[0]
}
