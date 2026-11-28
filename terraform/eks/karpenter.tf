# ---------------------------------------------------------------------------
# Karpenter: picks zone, instance type and capacity type per pending pod
# ---------------------------------------------------------------------------

# Controller IAM role (EKS Pod Identity), node IAM role + access entry,
# SQS interruption queue and EventBridge rules for Spot interruptions.
module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "~> 21.0"
  count   = var.enable_karpenter ? 1 : 0

  cluster_name = module.eks.cluster_name

  # The controller policy exceeds the 6,144-char managed policy limit;
  # inline role policies allow up to 10,240 chars.
  enable_inline_policy = true

  node_iam_role_use_name_prefix = false
  node_iam_role_name            = "${local.cluster_name}-karpenter-node"
  node_iam_role_additional_policies = {
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  tags = local.tags
}

resource "helm_release" "karpenter" {
  count = var.enable_karpenter ? 1 : 0

  name       = "karpenter"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = var.karpenter_version
  wait       = true

  values = [yamlencode({
    settings = {
      clusterName       = module.eks.cluster_name
      interruptionQueue = module.karpenter[0].queue_name
    }
    serviceAccount = {
      name = module.karpenter[0].service_account
    }
    # Single replica is enough for a lab; run it on the system node group
    replicas     = 1
    dnsPolicy    = "Default"
    nodeSelector = { "karpenter.sh/controller" = "true" }
    tolerations = [{
      key      = "CriticalAddonsOnly"
      operator = "Exists"
    }]
    controller = {
      resources = {
        requests = { cpu = "100m", memory = "256Mi" }
        limits   = { memory = "512Mi" }
      }
    }
  })]

  depends_on = [module.eks]
}

# NodePool + EC2NodeClass, packaged as a local chart so their CRDs (installed
# by the Karpenter chart above) don't have to exist at plan time.
resource "helm_release" "karpenter_resources" {
  count = var.enable_karpenter ? 1 : 0

  name      = "karpenter-resources"
  namespace = "kube-system"
  chart     = "${path.module}/charts/karpenter-resources"
  wait      = true

  values = [yamlencode({
    clusterName    = module.eks.cluster_name
    nodeRoleName   = module.karpenter[0].node_iam_role_name
    zones          = local.azs
    capacityTypes  = var.karpenter_capacity_types
    maxInstanceCpu = var.karpenter_max_instance_cpu
    cpuLimit       = var.karpenter_cpu_limit
    tags           = local.tags
  })]

  depends_on = [helm_release.karpenter]
}
