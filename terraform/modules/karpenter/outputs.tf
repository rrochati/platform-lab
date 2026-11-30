output "node_iam_role_name" {
  value = module.karpenter.node_iam_role_name
}

output "interruption_queue" {
  value = module.karpenter.queue_name
}
