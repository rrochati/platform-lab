# platform-lab

An EKS platform built with Terraform modules and Terragrunt: VPC, EKS with a
small system node group, and optional add-ons (Karpenter, EBS CSI, Fluent Bit,
and prescaling, which raises HPA floors before predictable traffic peaks).

## Layout

```
modules/                      # the "how": reusable Terraform, no providers, no backend
├── network/                  # VPC, subnets, optional NAT gateway
├── eks-cluster/              # control plane, core add-ons (pinned), system node group
├── platform-addons/          # composition of the optional add-ons below, one switch each
├── karpenter/                # IAM/SQS, controller, NodePool (charts/karpenter-resources)
├── ebs-storage/              # EBS CSI add-on + Pod Identity role, gp3 StorageClass
├── logging/                  # Fluent Bit add-on + role, CloudWatch log group
├── prescaling/               # metrics-server, Prometheus, adapter, exporter chart
└── state-backend/            # S3 state bucket (used by _global/bootstrap)

live/                         # the "where": configuration only
├── root.hcl                  # S3 backend (key = unit path) and AWS provider for every unit
├── context.hcl               # works out account/region/env/cluster from a unit's path
├── common.hcl                # project-wide settings
├── _units/                   # unit templates: network.hcl, eks.hcl, platform.hcl
└── lab/                      # ACCOUNT  account.hcl, account.local.hcl (ID, gitignored)
    ├── _global/bootstrap/    #          the account's state bucket (local state)
    └── us-east-1/            # REGION   region.hcl
        └── dev/              # ENV      env.hcl (VPC CIDR, NAT switch, modules_version)
            ├── network/      #          unit: VPC shared by the env's clusters
            └── clusters/
                └── main/     # CLUSTER  cluster.hcl -> EKS cluster platform-lab-dev-main
                    ├── eks/       # unit: control plane + system node group
                    └── platform/  # unit: add-on switches

apps/prescaling-exporter/     # exporter code, tests, Dockerfile (image on GHCR)
manifests/                    # Kubernetes workloads: pyapp, prescaling-demo
docs/                         # prescaling, releases, plain-Terraform alternative
.github/workflows/            # module checks; exporter tests + image build
```

Each unit has its own state, and units read each other's outputs through
Terragrunt `dependency` blocks. Settings cascade from the most general to the
most specific: `common.hcl` → `account.hcl` → `region.hcl` → `env.hcl` →
`cluster.hcl` → the unit's own `inputs`.

**Naming and tags.** Resources are named `<project>-<env>[-<cluster>]` (for
example `platform-lab-dev-main`), because EKS clusters, IAM roles and log
groups are unique per account and region. Every resource gets the tags
`Project`, `Environment`, `ManagedBy`, `TerraformPath` (the unit that created
it) and, inside a cluster, `Cluster`.

## Prerequisites

- Terraform: the version in `.terraform-version` (tfenv picks it up)
- Terragrunt >= 0.58
- AWS CLI v2, kubectl
- Docker, only to build the exporter image locally

## 1. Configure the account

The account ID stays out of git:

```bash
cp live/lab/account.local.hcl.example live/lab/account.local.hcl   # set account_id
```

Every AWS provider sets `allowed_account_ids`, so Terragrunt refuses to run
against any other account.

## 2. Sign in to AWS

```bash
aws login --profile platform-lab
```

Export the session for Terraform and Terragrunt. In bash or zsh:

```bash
eval "$(aws configure export-credentials --profile platform-lab --format env)"
```

In fish:

```fish
aws configure export-credentials --profile platform-lab --format env | source
```

The credentials are short-lived. Renew them before a long apply (an EKS
cluster takes ~15 minutes).

## 3. Bootstrap the state bucket (once per account)

```bash
cd live/lab/_global/bootstrap
terragrunt apply
```

The bucket is versioned, encrypted, TLS-only and blocks public access. Units
lock their state with S3 native locking (`use_lockfile`). The unit has
`prevent_destroy`, so a `run-all destroy` never removes it.

## 4. Create the environment

From the environment's directory, Terragrunt applies the units in dependency
order (network → eks → platform):

```bash
cd live/lab/us-east-1/dev
terragrunt run-all plan
terragrunt run-all apply
```

Or one unit at a time, from its directory:

```bash
cd live/lab/us-east-1/dev/clusters/main/eks
terragrunt apply
```

Then point kubectl at the cluster:

```bash
aws eks update-kubeconfig --region us-east-1 --name platform-lab-dev-main
kubectl get nodes
```

Timing: network ~2 minutes, eks ~15, platform ~5.

## What gets created

| Unit | Resources |
|---|---|
| `network` | VPC with private /20 and public /24 subnets in `us-east-1a/b/c`; nodes in the public subnets unless the NAT gateway is on |
| `eks` | EKS control plane with public + private API endpoint; core add-ons vpc-cni, kube-proxy, coredns, eks-pod-identity-agent; **system node group** of 1× `t4g.medium` (arm64) |
| `platform` | Each behind a switch: **Karpenter** (one `NodePool`: arm64, Spot preferred, c/m/r/t families, ≤4 vCPU per node, 8 vCPU total cap); **EBS CSI** + default `gp3` StorageClass; **Fluent Bit** → CloudWatch Logs `/aws/eks/<cluster>/containers`; **prescaling** ([docs/prescaling.md](docs/prescaling.md)) |

Karpenter picks the network's subnets and the cluster's node security group by
ID, so the VPC can be shared by several clusters.

**EKS add-on versions are pinned** in the modules and move with a module
release. To test or roll back a single add-on on one cluster, override it in
`cluster.hcl` (`addon_versions = { coredns = "v1.14.7-eksbuild.28" }`). List
the versions for a Kubernetes release with:

```bash
aws eks describe-addon-versions --kubernetes-version 1.36 --addon-name coredns \
  --query 'addons[0].addonVersions[].addonVersion'
```

## Cost switches

Everything optional is **off by default** in the modules. Each switch lives
at the level it belongs to:

| File | Switch | Adds when `true` |
|---|---|---|
| `dev/env.hcl` | `enable_nat_gateway` | NAT gateway; nodes move to the private subnets |
| `clusters/main/cluster.hcl` | `dedicated_system_nodes` | `CriticalAddonsOnly` taint on the system node group (use with Karpenter) |
| `clusters/main/platform/terragrunt.hcl` | `enable_karpenter` | Karpenter, its NodePool, IAM roles and SQS queue |
| | `enable_ebs_csi` | EBS CSI add-on, its IAM role, default `gp3` StorageClass |
| | `enable_fluent_bit` | Fluent Bit add-on, its IAM role, CloudWatch log group |
| | `enable_prescaling` | metrics-server, Prometheus, prometheus-adapter, prescaling exporter |

The dev cluster currently runs with Karpenter, prescaling and dedicated
system nodes on.

- **NAT gateway**: without it, nodes run in the public subnets with public
  IPs. The node security group still blocks inbound traffic from the
  internet. After changing `enable_nat_gateway`, apply `network` and then
  each cluster's `eks` unit (the system node group moves subnets).
- **Karpenter and the taint go together.** With the taint and no Karpenter,
  workloads have nowhere to run; the platform unit warns when the two
  disagree.
- **EBS CSI**: without it PVCs stay `Pending`, so the pyapp demo needs it.

Before switching an add-on off again:

- **Karpenter**: delete workloads first and wait for `kubectl get nodeclaims`
  to be empty, or its EC2 instances are left running outside Terraform.
- **EBS CSI**: delete PVCs first (`kubectl delete -k manifests/pyapp`), or the
  EBS volumes are orphaned.
- **Fluent Bit**: the log group and its logs are deleted.

## Growing the platform

Adding something means adding a folder; no Terraform changes:

| To add | Create |
|---|---|
| A cluster in dev | `live/lab/us-east-1/dev/clusters/<name>/` (copy `main/`, edit `cluster.hcl`) |
| An environment | `live/lab/us-east-1/<env>/` with its own `env.hcl` and a different `vpc_cidr` |
| A region | `live/lab/<region>/region.hcl` and its environments |
| An account | `live/<account>/account.hcl`, `account.local.hcl`, `_global/bootstrap`, then its regions |

Environments other than dev should pin a module release in `env.hcl`
(`modules_version = "modules-v1.0.0"`) instead of using the local checkout.
See [docs/releases.md](docs/releases.md).

## Demo apps

`manifests/pyapp`: StatefulSet of 3 `python:3.14-slim` pods, one per zone
(`topologySpreadConstraints`), each with its own 1 Gi EBS volume. Needs
`enable_ebs_csi = true`.

```bash
kubectl apply -k manifests/pyapp
```

`manifests/prescaling-demo`: a Deployment and an HPA with prescaling
annotations. See [docs/prescaling.md](docs/prescaling.md).

Watching Karpenter place pods:

```bash
kubectl get nodes -L topology.kubernetes.io/zone,node.kubernetes.io/instance-type,karpenter.sh/capacity-type
kubectl get nodeclaims
kubectl -n kube-system logs deploy/karpenter -f
```

## Destroying

Karpenter-launched EC2 instances and the apps' EBS volumes are not in
Terraform state. Remove the apps first, then destroy in reverse order:

```bash
kubectl delete -k manifests/pyapp
kubectl delete -k manifests/prescaling-demo
kubectl get nodeclaims              # wait until empty (consolidation)
cd live/lab/us-east-1/dev
terragrunt run-all destroy          # platform -> eks -> network
```

The account's state bucket (`_global/bootstrap`) is never destroyed.

**Cost.** The EKS control plane, NAT gateway and EC2 nodes are billed hourly.
Destroy the clusters when not in use; the network costs nothing without the
NAT gateway.

## More

- [docs/prescaling.md](docs/prescaling.md): how prescaling works and how to try it
- [docs/releases.md](docs/releases.md): module releases and the exporter image
- [docs/terraform-without-terragrunt.md](docs/terraform-without-terragrunt.md): the same layout in plain Terraform
- [docs/roadmap.md](docs/roadmap.md): what the next version of the layout may change
