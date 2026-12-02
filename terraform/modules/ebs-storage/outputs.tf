output "storage_class_name" {
  value = kubernetes_storage_class_v1.gp3.metadata[0].name
}

output "iam_role_arn" {
  value = aws_iam_role.ebs_csi.arn
}
