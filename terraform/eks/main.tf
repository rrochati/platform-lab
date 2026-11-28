locals {
  cluster_name = coalesce(var.cluster_name, "${var.project}-${var.environment}")
  azs          = var.availability_zones

  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
    Stack       = "eks"
  }

  container_log_group = "/aws/eks/${local.cluster_name}/containers"

  # Without a NAT gateway, private subnets have no internet egress, so nodes
  # go in the public subnets (with public IPs) to pull images and reach AWS APIs.
  node_subnet_ids = var.enable_nat_gateway ? module.vpc.private_subnets : module.vpc.public_subnets

  # Karpenter launches nodes into subnets carrying this tag
  karpenter_discovery_tag = { "karpenter.sh/discovery" = local.cluster_name }
}

# ---------------------------------------------------------------------------
# EKS add-ons. Core ones always run; optional ones follow var.enable_*.
# ---------------------------------------------------------------------------
locals {
  addon_enabled = {
    aws-ebs-csi-driver = var.enable_ebs_csi
    fluent-bit         = var.enable_fluent_bit
    metrics-server     = var.enable_prescaling
  }

  all_addons = {
    # Networking / core
    vpc-cni = {
      before_compute = true
    }
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    coredns    = {}

    # Resource metrics (CPU/memory) for HPAs; part of the prescaling stack
    metrics-server = {
      preserve = false
    }

    # Storage: EBS CSI driver, credentials via EKS Pod Identity
    # preserve = false: switching an add-on off also deletes its workloads
    aws-ebs-csi-driver = {
      preserve = false
      pod_identity_association = [{
        role_arn        = try(aws_iam_role.ebs_csi[0].arn, null)
        service_account = "ebs-csi-controller-sa"
      }]
    }

    # Logging: Fluent Bit (EKS community add-on) -> CloudWatch Logs
    # Community add-on: doesn't accept pod_identity_association, so the
    # association is a separate resource (iam.tf)
    fluent-bit = {
      preserve = false
      configuration_values = jsonencode({
        resources = {
          requests = { cpu = "50m", memory = "64Mi" }
          limits   = { memory = "128Mi" }
        }
        config = {
          outputs = <<-EOT
            [OUTPUT]
                Name              cloudwatch_logs
                Match             kube.*
                region            ${var.aws_region}
                log_group_name    ${local.container_log_group}
                log_stream_prefix pod-
                auto_create_group Off
          EOT
        }
      })
    }
  }

  eks_addons = { for k, v in local.all_addons : k => v if lookup(local.addon_enabled, k, true) }
}

# ---------------------------------------------------------------------------
# VPC
# ---------------------------------------------------------------------------
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "${local.cluster_name}-vpc"
  cidr = var.vpc_cidr
  azs  = local.azs

  # /20 private subnets for pods/nodes, /24 public subnets for load balancers
  private_subnets = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets  = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 48)]

  enable_nat_gateway     = var.enable_nat_gateway
  single_nat_gateway     = var.single_nat_gateway
  one_nat_gateway_per_az = !var.single_nat_gateway

  # Nodes live in the public subnets when there's no NAT gateway
  map_public_ip_on_launch = !var.enable_nat_gateway

  enable_dns_hostnames = true
  enable_dns_support   = true

  public_subnet_tags = merge(
    { "kubernetes.io/role/elb" = 1 },
    var.enable_nat_gateway ? {} : local.karpenter_discovery_tag,
  )

  private_subnet_tags = merge(
    { "kubernetes.io/role/internal-elb" = 1 },
    var.enable_nat_gateway ? local.karpenter_discovery_tag : {},
  )
}

# ---------------------------------------------------------------------------
# EKS
# ---------------------------------------------------------------------------
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = local.cluster_name
  kubernetes_version = var.kubernetes_version

  endpoint_public_access       = var.endpoint_public_access
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs
  endpoint_private_access      = true

  # Grants the identity running Terraform cluster-admin via an EKS access entry
  enable_cluster_creator_admin_permissions = true

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Karpenter attaches this security group to the nodes it launches
  node_security_group_tags = {
    "karpenter.sh/discovery" = local.cluster_name
  }

  # Core add-ons + whichever optional ones are enabled (see locals below)
  addons = local.eks_addons

  # Small static node group for cluster-critical pods only: the Karpenter
  # controller (it can't run on nodes it manages), CoreDNS, EBS CSI controller.
  # The taint keeps application pods off it, so they land on Karpenter nodes.
  eks_managed_node_groups = {
    system = {
      subnet_ids     = local.node_subnet_ids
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

      # Without Karpenter there are no other nodes, so drop the taint and
      # let workloads run here.
      taints = var.enable_karpenter ? {
        critical_addons = {
          key    = "CriticalAddonsOnly"
          value  = "true"
          effect = "NO_SCHEDULE"
        }
      } : {}
    }
  }

  tags = local.tags
}
