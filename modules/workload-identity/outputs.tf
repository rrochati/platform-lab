output "role_arn" {
  value = aws_iam_role.this.arn
}

output "role_name" {
  value = aws_iam_role.this.name
}

output "namespace" {
  value = var.namespace
}

output "service_account" {
  value = var.service_account
}
