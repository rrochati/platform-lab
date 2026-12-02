output "state_bucket_name" {
  description = "S3 bucket holding Terraform state for this account."
  value       = aws_s3_bucket.tfstate.id
}

output "lock_table_name" {
  description = "DynamoDB lock table. Unused since the units moved to S3 native locking (use_lockfile); kept until it is retired on purpose."
  value       = aws_dynamodb_table.tf_locks.name
}
