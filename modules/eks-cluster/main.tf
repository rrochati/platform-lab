# EKS control plane, core add-ons and a small static "system" node group.
# Optional add-ons (storage, logging, metrics) live in their own modules and
# are installed by the platform stack.

data "aws_region" "current" {}

# Kubernetes versions in standard support, for when kubernetes_version is unset
data "aws_eks_cluster_versions" "standard" {
  count = var.kubernetes_version == null ? 1 : 0

  version_status = "STANDARD_SUPPORT"
}

locals {
  # Newest version in standard support. Versions are compared numerically
  # ("1.9" < "1.37"): pad major and minor, sort, take the last.
  standard_versions = var.kubernetes_version == null ? {
    for v in data.aws_eks_cluster_versions.standard[0].cluster_versions[*].cluster_version :
    format("%04d.%04d", split(".", v)[0], split(".", v)[1]) => v
  } : {}
  kubernetes_version = coalesce(var.kubernetes_version, try(local.standard_versions[reverse(sort(keys(local.standard_versions)))[0]], null))

  # Core add-ons: a version from var.addon_versions, or (null) the most recent
  # one compatible with kubernetes_version, which the EKS module looks up.
  core_addon_versions = {
    for name in ["vpc-cni", "eks-pod-identity-agent", "kube-proxy", "coredns"] :
    name => lookup(var.addon_versions, name, null)
  }
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = var.name
  kubernetes_version = local.kubernetes_version

  endpoint_public_access       = var.endpoint_public_access
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs
  endpoint_private_access      = true

  # Grants the identity running Terraform cluster-admin via an EKS access entry
  enable_cluster_creator_admin_permissions = true

  vpc_id     = var.vpc_id
  subnet_ids = var.control_plane_subnet_ids

  node_security_group_tags = var.node_security_group_tags

  # Core add-ons only; every cluster needs them
  addons = {
    vpc-cni = {
      addon_version  = local.core_addon_versions["vpc-cni"]
      before_compute = true
    }
    eks-pod-identity-agent = {
      addon_version  = local.core_addon_versions["eks-pod-identity-agent"]
      before_compute = true
    }
    kube-proxy = {
      addon_version = local.core_addon_versions["kube-proxy"]
    }
    coredns = {
      addon_version = local.core_addon_versions["coredns"]
    }
  }

  # Cluster-critical pods: the Karpenter controller (it can't run on nodes it
  # manages), CoreDNS, EBS CSI controller. With dedicated_system_nodes the
  # taint keeps application pods off, so they land on Karpenter nodes.
  eks_managed_node_groups = {
    system = {
      subnet_ids     = var.node_subnet_ids
      ami_type       = "AL2023_ARM_64_STANDARD"
      instance_types = var.system_node_instance_types
      capacity_type  = "ON_DEMAND"

      min_size     = var.system_node_min_size
      max_size     = var.system_node_max_size
      desired_size = var.system_node_desired_size

      labels = {
        role                      = "system"
        "karpenter.sh/controller" = "true"
      }

      taints = var.dedicated_system_nodes ? {
        critical_addons = {
          key    = "CriticalAddonsOnly"
          value  = "true"
          effect = "NO_SCHEDULE"
        }
      } : {}
    }
  }

  tags = var.tags
}
