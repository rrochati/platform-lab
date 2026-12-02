# Karpenter: picks zone, instance type and capacity type per pending pod.
# Nodes go into the given subnets and security groups (selected by ID).

# Controller IAM role (EKS Pod Identity), node IAM role + access entry,
# SQS interruption queue and EventBridge rules for Spot interruptions.
module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "~> 21.0"

  cluster_name = var.cluster_name

  # The controller policy exceeds the 6,144-char managed policy limit;
  # inline role policies allow up to 10,240 chars.
  enable_inline_policy = true

  node_iam_role_use_name_prefix = false
  node_iam_role_name            = "${var.cluster_name}-karpenter-node"
  node_iam_role_additional_policies = {
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  tags = var.tags
}

resource "helm_release" "karpenter" {
  name       = "karpenter"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = var.chart_version
  wait       = true

  values = [yamlencode({
    settings = {
      clusterName       = var.cluster_name
      interruptionQueue = module.karpenter.queue_name
    }
    serviceAccount = {
      name = module.karpenter.service_account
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
}

# NodePool + EC2NodeClass, packaged as a local chart so their CRDs (installed
# by the Karpenter chart above) don't have to exist at plan time.
resource "helm_release" "karpenter_resources" {
  name      = "karpenter-resources"
  namespace = "kube-system"
  chart     = "${path.module}/charts/karpenter-resources"
  wait      = true

  values = [yamlencode({
    clusterName      = var.cluster_name
    nodeRoleName     = module.karpenter.node_iam_role_name
    subnetIds        = var.subnet_ids
    securityGroupIds = var.security_group_ids
    zones            = var.zones
    capacityTypes    = var.capacity_types
    maxInstanceCpu   = var.max_instance_cpu
    cpuLimit         = var.cpu_limit
    tags             = var.tags
  })]

  depends_on = [helm_release.karpenter]
}
