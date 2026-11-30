# Read by the platform stack through terraform_remote_state

output "cluster_name" {
  value = module.eks_cluster.cluster_name
}

output "cluster_endpoint" {
  value = module.eks_cluster.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  value = module.eks_cluster.cluster_certificate_authority_data
}

output "cluster_version" {
  value = module.eks_cluster.cluster_version
}

output "cluster_oidc_issuer_url" {
  value = module.eks_cluster.cluster_oidc_issuer_url
}

output "dedicated_system_nodes" {
  value = module.eks_cluster.dedicated_system_nodes
}

output "configure_kubectl" {
  description = "Command to update your kubeconfig."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks_cluster.cluster_name}"
}
