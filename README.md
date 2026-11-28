# platform-lab

## Layout

```
terraform/
├── bootstrap/   # S3 bucket + DynamoDB lock table for remote state (local state)
└── eks/         # VPC, EKS, add-ons, Karpenter, default StorageClass (state in S3)
manifests/
└── pyapp/       # Demo app (kustomize), applied with kubectl / Argo CD
```

## Prerequisites

- Terraform >= 1.6
- AWS CLI v2 authenticated to the target account (`aws sts get-caller-identity`)
- kubectl

## 1. Configure account and region

Account-specific files are gitignored. Create them from the examples:

```bash
cp terraform/bootstrap/terraform.tfvars.example terraform/bootstrap/terraform.tfvars
cp terraform/eks/terraform.tfvars.example       terraform/eks/terraform.tfvars
cp terraform/eks/backend.hcl.example            terraform/eks/backend.hcl
```

Set `aws_account_id` and `aws_region` in all three (the bucket name in
`backend.hcl` embeds both). Both providers use `allowed_account_ids`, so
Terraform refuses to run against any other account.

## 1b. Sign in to AWS

```bash
aws login --profile platform-lab     # AWS CLI >= 2.32, short-lived credentials
export AWS_PROFILE=platform-lab
aws sts get-caller-identity
```

## 2. Bootstrap the state backend (once per account/region)

```bash
cd terraform/bootstrap
terraform init
terraform apply
terraform output -raw backend_hcl   # matches terraform/eks/backend.hcl
```

The bucket is versioned, encrypted, TLS-only and blocks public access. The
bucket and table have `prevent_destroy` set.

## 3. Create the EKS cluster

```bash
cd terraform/eks
terraform init -backend-config=backend.hcl
terraform plan -out eks.tfplan
terraform apply eks.tfplan
$(terraform output -raw configure_kubectl)
kubectl get nodes
```

Creation takes ~15 minutes.

## What gets created

- VPC in `us-east-1a/b/c`: private /20 subnets, public /24 subnets; nodes in the public subnets unless the NAT gateway is enabled (see [Cost switches](#cost-switches))
- EKS control plane (Kubernetes 1.36) with public + private API endpoint
- Add-ons: vpc-cni, kube-proxy, coredns, eks-pod-identity-agent; optionally aws-ebs-csi-driver, fluent-bit
- **System node group**: 1× `t4g.medium` (arm64). With Karpenter on it is tainted `CriticalAddonsOnly` and runs only Karpenter, CoreDNS and the EBS CSI controller; with Karpenter off it runs everything
- **Karpenter** (optional; Helm, v1.14 LTS) with one `NodePool`: arm64, Spot preferred (on-demand fallback), c/m/r/t families, ≤4 vCPU per node, 8 vCPU total cap, zones a/b/c, consolidation after 1 min
- Container logs (optional) → CloudWatch Logs `/aws/eks/<cluster>/containers` (7-day retention) via Fluent Bit
- Default `gp3` StorageClass (with EBS CSI; encrypted, `WaitForFirstConsumer`)

Layout:

```
terraform/eks/
├── main.tf          # VPC, EKS, add-ons, system node group
├── iam.tf           # Pod Identity roles for EBS CSI and Fluent Bit, log group
├── karpenter.tf     # Karpenter IAM/SQS (module) + Helm releases
├── charts/karpenter-resources/   # NodePool + EC2NodeClass
└── storage.tf       # default gp3 StorageClass
```

## 4. Deploy the demo app

`manifests/pyapp`: StatefulSet of 3 `python:3.14-slim` pods (python + bash),
one per zone via `topologySpreadConstraints` (`maxSkew: 1`, `minDomains: 3`),
each with its own 1 Gi EBS volume in its zone.

```bash
kubectl apply -k manifests/pyapp
```

## Watch Karpenter place the app

```bash
kubectl get nodes -L topology.kubernetes.io/zone,node.kubernetes.io/instance-type,karpenter.sh/capacity-type
kubectl -n app get pods -o wide
kubectl -n app get pvc
kubectl -n kube-system logs deploy/karpenter -f
kubectl get nodeclaims
aws logs tail /aws/eks/platform-lab-dev/containers --follow
kubectl -n app exec -it pyapp-0 -- bash
```

## Cost switches

Everything optional is **off by default**. The core add-ons (vpc-cni,
kube-proxy, coredns, eks-pod-identity-agent) always run. Turn the rest on in
`terraform/eks/terraform.tfvars`:

| Variable             | Adds when `true`                                                  |
|----------------------|-------------------------------------------------------------------|
| `enable_nat_gateway` | NAT gateway; nodes move to the private subnets                    |
| `enable_ebs_csi`     | EBS CSI add-on, its IAM role, default `gp3` StorageClass          |
| `enable_fluent_bit`  | Fluent Bit add-on, its IAM role, CloudWatch log group             |
| `enable_karpenter`   | Karpenter, its NodePool, IAM roles and SQS queue                  |

Or for one run:

```bash
terraform plan -var enable_karpenter=true -var enable_ebs_csi=true -out eks.tfplan
terraform apply eks.tfplan
```

With the defaults:

- **No NAT gateway**: nodes run in the public subnets with public IPs so they
  can pull images. The node security group still blocks inbound traffic from
  the internet. Turning NAT on later replaces the system node group.
- **No Karpenter**: the system node group loses its `CriticalAddonsOnly`
  taint and runs everything. Scale it with `system_node_desired_size`.
- **No EBS CSI**: PVCs stay `Pending`, so the pyapp demo needs
  `enable_ebs_csi = true`.

**Change `enable_nat_gateway` in its own apply**, not together with
`enable_karpenter`. Doing both at once makes Terraform report a dependency
cycle (the Helm provider depends on the subnets being retagged). Nothing is
changed when that happens; apply the add-on switch first, then NAT.

Before switching an add-on off again:

- **Karpenter**: delete workloads first and wait for `kubectl get nodeclaims`
  to be empty, or its EC2 instances are left running outside Terraform.
- **EBS CSI**: delete PVCs first (`kubectl delete -k manifests/pyapp`), or the
  EBS volumes are orphaned.
- **Fluent Bit**: the log group and its logs are deleted.

## Destroying

Karpenter-launched EC2 instances and the app's EBS volumes are not in
Terraform state. Remove the app first, then destroy:

```bash
kubectl delete -k manifests/pyapp   # PVCs/EBS volumes are deleted with it
kubectl get nodeclaims              # wait until empty (consolidation)
cd terraform/eks && terraform destroy
```

## Cost note

EKS control plane, NAT gateway and EC2 nodes are billed hourly. Tear down with
`terraform destroy` in `terraform/eks` when not in use.
