# Set common variables for the cluster. Read by root.hcl (Cluster tag) and by
# _envcommon/eks.hcl and _envcommon/platform.hcl.
locals {
  # EKS cluster name: <project>-<environment>-<cluster> = platform-lab-dev-media-app.
  # Keep it equal to this folder's name.
  cluster = "media-app"

  # --- Versions ------------------------------------------------------------
  # Remove a line to get the most recent version, looked up at plan time:
  # kubernetes_version -> the newest in standard support, an add-on -> the
  # newest compatible with the cluster's Kubernetes version. Unpinned versions
  # move on their own: a later plan can propose an upgrade (the control plane
  # one minor at a time). Pin everything outside dev.
  #   aws eks describe-cluster-versions --query 'clusterVersions[].[clusterVersion,versionStatus]'
  #   aws eks describe-addon-versions --kubernetes-version 1.37 --addon-name coredns \
  #     --query 'addons[0].addonVersions[].addonVersion'
  kubernetes_version = "1.37"

  addon_versions = {
    # Core add-ons (eks unit). kube-proxy follows the Kubernetes minor.
    vpc-cni                = "v1.23.3-eksbuild.2"
    eks-pod-identity-agent = "v1.5.0-eksbuild.3"
    kube-proxy             = "v1.37.0-eksbuild.39"
    coredns                = "v1.14.7-eksbuild.35"

    # Optional add-ons (platform unit), used when their switch is on
    aws-ebs-csi-driver = "v1.69.0-eksbuild.1"
    fluent-bit         = "v5.2.0-eksbuild.1"
    metrics-server     = "v0.9.1-eksbuild.2"
  }

  # VPC the cluster runs in: a unit under <env>/network/
  vpc = "internal"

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
