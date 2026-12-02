output "prometheus_url" {
  description = "In-cluster Prometheus URL."
  value       = local.prometheus_url
}

output "namespace" {
  value = var.namespace
}
