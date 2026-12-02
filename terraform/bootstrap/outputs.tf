output "state_bucket_name" {
  description = "S3 bucket holding Terraform state."
  value       = aws_s3_bucket.tfstate.id
}

output "lock_table_name" {
  description = "DynamoDB table used for state locking."
  value       = aws_dynamodb_table.tf_locks.name
}

output "backend_hcl" {
  description = "Paste into terraform/stacks/backend.hcl (each stack sets its own key)."
  value       = <<-EOT
    bucket         = "${aws_s3_bucket.tfstate.id}"
    region         = "${var.aws_region}"
    dynamodb_table = "${aws_dynamodb_table.tf_locks.name}"
    encrypt        = true
  EOT
}
