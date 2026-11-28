output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "cluster_version" {
  value = module.eks.cluster_version
}

output "cluster_oidc_issuer_url" {
  value = module.eks.cluster_oidc_issuer_url
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "private_subnet_ids" {
  value = module.vpc.private_subnets
}

output "configure_kubectl" {
  description = "Command to update your kubeconfig."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}

output "availability_zones" {
  value = local.azs
}

output "container_log_group" {
  value = try(aws_cloudwatch_log_group.containers[0].name, null)
}

output "karpenter_node_role_name" {
  value = try(module.karpenter[0].node_iam_role_name, null)
}

output "karpenter_interruption_queue" {
  value = try(module.karpenter[0].queue_name, null)
}

output "prometheus_url" {
  description = "In-cluster Prometheus URL (prescaling stack)."
  value       = var.enable_prescaling ? local.prometheus_url : null
}
