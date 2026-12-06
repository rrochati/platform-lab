# Set common variables for the cluster. Read by root.hcl (Cluster tag) and by
# _envcommon/eks.hcl and _envcommon/platform.hcl.
locals {
  # EKS cluster name: <project>-<environment>-<cluster> = platform-lab-dev-media-app.
  # Keep it equal to this folder's name.
  cluster = "media-app"

  kubernetes_version = "1.36"

  # VPC the cluster runs in: a unit under <env>/network/
  vpc = "internal"

  # EKS add-on versions are pinned in the modules (they move with a module
  # release). Override one here only to test or roll back a single add-on:
  #   addon_versions = { coredns = "v1.14.7-eksbuild.28" }
  addon_versions = {}

  # Restrict to your own IP, e.g. ["203.0.113.10/32"]
  endpoint_public_access_cidrs = ["0.0.0.0/0"]

  # Static system node group (Karpenter controller, CoreDNS, EBS CSI controller)
  system_node_instance_types = ["t4g.medium"]
  system_node_min_size       = 1
  system_node_max_size       = 2
  system_node_desired_size   = 1

  # Taint the system nodes so workloads land on Karpenter nodes. Keep it in
  # step with enable_karpenter in platform/terragrunt.hcl.
  dedicated_system_nodes = true
}
