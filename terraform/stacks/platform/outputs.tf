output "karpenter_node_role_name" {
  value = try(module.karpenter[0].node_iam_role_name, null)
}

output "karpenter_interruption_queue" {
  value = try(module.karpenter[0].interruption_queue, null)
}

output "container_log_group" {
  value = try(module.logging[0].log_group_name, null)
}

output "prometheus_url" {
  description = "In-cluster Prometheus URL (prescaling)."
  value       = try(module.prescaling[0].prometheus_url, null)
}
