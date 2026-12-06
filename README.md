# platform-lab

An EKS platform built with Terraform modules and Terragrunt: two VPCs, EKS with a
small system node group, and optional add-ons (Karpenter, EBS CSI, Fluent Bit,
and prescaling, which raises HPA floors before predictable traffic peaks).

## Layout

```
modules/                      # the "how": reusable Terraform, no providers, no backend
├── network/                  # VPC, private subnets, optional public subnets + NAT gateway
├── eks-cluster/              # control plane, core add-ons, system node group
├── platform-addons/          # composition of the optional add-ons below, one switch each
├── karpenter/                # IAM/SQS, controller, NodePool (charts/karpenter-resources)
├── ebs-storage/              # EBS CSI add-on + Pod Identity role, gp3 StorageClass
├── logging/                  # Fluent Bit add-on + role, CloudWatch log group
├── prescaling/               # metrics-server, Prometheus, adapter, exporter chart
├── s3-bucket/                # private app bucket: no public access, TLS 1.2+, versioning
├── workload-identity/        # IAM role + Pod Identity for one namespace/service account
└── state-backend/            # S3 state bucket (used by _global/bootstrap)

live/                         # the "where": configuration only
├── root.hcl                  # S3 backend (key = unit path) and AWS provider for every unit
├── common.hcl                # project-wide settings
├── _envcommon/               # per-component config shared by every env (network, eks, platform, s3-bucket, ...)
└── lab/                      # ACCOUNT  account.hcl, account.local.hcl (ID, gitignored)
    ├── _global/bootstrap/    #          the account's state bucket (local state)
    └── us-east-1/            # REGION   region.hcl
        └── dev/              # ENV      env.hcl (VPCs: CIDR, public subnets, NAT)
            ├── network/
            │   ├── internal/ #          unit: VPC the env's clusters run in
            │   └── external/ #          unit: edge VPC, no internet access yet
            ├── storage/
            │   └── media/    #          unit: bucket (incoming/, published/, tmp/), outside any cluster
            └── clusters/
                └── media-app/# CLUSTER  cluster.hcl -> EKS cluster platform-lab-dev-media-app (vpc = "internal")
                    ├── eks/       # unit: control plane + system node group
                    ├── platform/  # unit: add-on switches
                    └── workloads/
                        └── media-app/ # unit: IAM role of media-app/media-app (reads published/)

apps/prescaling-exporter/     # exporter code, tests, Dockerfile (image on GHCR)
manifests/                    # Kubernetes workloads: pyapp, prescaling-demo, media-app
docs/                         # prescaling, storage and IAM, releases, plain-Terraform alternative
.github/workflows/            # module checks; exporter tests + image build
```

The layout follows Gruntwork's
[terragrunt-infrastructure-live-example](https://github.com/gruntwork-io/terragrunt-infrastructure-live-example):

- Each folder with a `terragrunt.hcl` is a **unit**, with its own state.
  Units read each other's outputs through Terragrunt `dependency` blocks.
- Each level has a variables file: `common.hcl` → `account.hcl` →
  `region.hcl` → `env.hcl` → `cluster.hcl`. Configuration reads them with
  `find_in_parent_folders("<level>.hcl")`.
- A unit's `terragrunt.hcl` includes `root.hcl` (backend and provider) and
  `_envcommon/<component>.hcl` (module inputs and dependencies, the same in
  every environment). It sets the module version itself and may override
  `inputs`.

Two additions to Gruntwork's example: `common.hcl` for project-wide settings,
and a `clusters/<cluster>/` level with `cluster.hcl`, so an environment can
run several clusters.

**Naming and tags.** Resources are named `<project>-<env>[-<cluster>]` (for
example `platform-lab-dev-media-app`), because EKS clusters, IAM roles and log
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
cp live/lab/account.local.hcl.example live/lab/account.local.hcl   # set aws_account_id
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
order (network/* and storage/* → eks → platform and workloads/*):

```bash
cd live/lab/us-east-1/dev
terragrunt run-all plan
terragrunt run-all apply
```

Or one unit at a time, from its directory:

```bash
cd live/lab/us-east-1/dev/clusters/media-app/eks
terragrunt apply
```

Then point kubectl at the cluster:

```bash
aws eks update-kubeconfig --region us-east-1 --name platform-lab-dev-media-app
kubectl get nodes
```

Timing: each VPC ~2 minutes, eks ~15, platform ~5.

## What gets created

| Unit | Resources |
|---|---|
| `network/internal` | VPC `platform-lab-dev-internal` (10.0.0.0/16) with private /20 and public /24 subnets in `us-east-1a/b/c`; nodes in the public subnets unless the NAT gateway is on |
| `network/external` | VPC `platform-lab-dev-external` (10.1.0.0/16) with private /20 subnets only: no internet gateway, no NAT, not connected to `internal`. A placeholder for the future edge (ingress/egress) |
| `eks` | EKS control plane with public + private API endpoint; core add-ons vpc-cni, kube-proxy, coredns, eks-pod-identity-agent; **system node group** of 1× `t4g.medium` (arm64) |
| `storage/media` | Bucket `platform-lab-dev-media-<account>-<region>`: private, SSE-S3, TLS 1.2+ only, versioning (old versions kept 30 days). Keys by stage: `incoming/`, `published/`, `tmp/` (expires after 1 day). See [docs/storage-and-iam.md](docs/storage-and-iam.md) |
| `workloads/media-app` | IAM role for the `media-app/media-app` service account through EKS Pod Identity: read-only on `published/` in `storage/media` |
| `platform` | Each behind a switch: **Karpenter** (one `NodePool`: arm64, Spot preferred, c/m/r/t families, ≤4 vCPU per node, 8 vCPU total cap); **EBS CSI** + default `gp3` StorageClass; **Fluent Bit** → CloudWatch Logs `/aws/eks/<cluster>/containers`; **prescaling** ([docs/prescaling.md](docs/prescaling.md)) |

Each cluster picks its VPC with `vpc` in `cluster.hcl`. Karpenter selects the
VPC's subnets and the cluster's node security group by ID, so a VPC can be
shared by several clusters. The CIDRs don't overlap, so the VPCs can be peered
or attached to a transit gateway later.

**A note on the names.** Today `internal` is the VPC that reaches the
internet: its nodes run in public subnets so the lab doesn't pay for a NAT
gateway, while `external` has no internet access at all. This flips once
`external` becomes the real edge, with egress centralized through a transit
gateway: `internal` then loses its public subnets and sends its traffic out
through `external` (see [docs/roadmap.md](docs/roadmap.md)).

**Kubernetes and EKS add-on versions are set per cluster**, in
`cluster.hcl` (`kubernetes_version` and the `addon_versions` map, core and
optional add-ons together). Anything left out gets the most recent version,
looked up at plan time: Kubernetes, the newest in standard support; an
add-on, the newest compatible with the cluster's Kubernetes version. An
unpinned version moves on its own, so a later plan can propose an upgrade
(the control plane one minor at a time); pin everything outside dev. List the
versions with:

```bash
aws eks describe-cluster-versions --query 'clusterVersions[].[clusterVersion,versionStatus]'
aws eks describe-addon-versions --kubernetes-version 1.37 --addon-name coredns \
  --query 'addons[0].addonVersions[].addonVersion'
```

## Cost switches

Everything optional is **off by default** in the modules. Each switch lives
at the level it belongs to:

| File | Switch | Adds when `true` |
|---|---|---|
| `dev/env.hcl` (per VPC in `vpcs`) | `enable_public_subnets` | Public subnets and an internet gateway (off: no route to the internet) |
| | `enable_nat_gateway` | NAT gateway; nodes move to the private subnets (needs public subnets) |
| | `enable_s3_gateway_endpoint` | S3 gateway endpoint (free; on for `internal`) |
| `clusters/media-app/cluster.hcl` | `dedicated_system_nodes` | `CriticalAddonsOnly` taint on the system node group (use with Karpenter) |
| `clusters/media-app/platform/terragrunt.hcl` | `enable_karpenter` | Karpenter, its NodePool, IAM roles and SQS queue |
| | `enable_ebs_csi` | EBS CSI add-on, its IAM role, default `gp3` StorageClass |
| | `enable_fluent_bit` | Fluent Bit add-on, its IAM role, CloudWatch log group |
| | `enable_prescaling` | metrics-server, Prometheus, prometheus-adapter, prescaling exporter |

The dev cluster currently runs with Karpenter, prescaling and dedicated
system nodes on.

- **NAT gateway**: without it, nodes run in the public subnets with public
  IPs. The node security group still blocks inbound traffic from the
  internet. After changing `enable_nat_gateway`, apply that VPC's unit and then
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
| A cluster in dev | `live/lab/us-east-1/dev/clusters/<name>/` (copy `media-app/`, set `cluster = "<name>"` in `cluster.hcl`) |
| An environment | `live/lab/us-east-1/<env>/` with its own `env.hcl` and non-overlapping VPC CIDRs |
| A region | `live/lab/<region>/region.hcl` and its environments |
| An account | `live/<account>/account.hcl`, `account.local.hcl`, `_global/bootstrap`, then its regions |
| A bucket | `live/lab/us-east-1/dev/storage/<name>/` (copy `media/`) |
| AWS access for a workload | `clusters/<cluster>/workloads/<name>/` (copy `media-app/`, set namespace, service account, buckets) |

Units outside dev should pin a module release in their `terragrunt.hcl`
(`source = "${include.envcommon.locals.base_source_url}?ref=modules-v1.0.0"`)
instead of using the local checkout. See [docs/releases.md](docs/releases.md).

## Demo apps

`manifests/pyapp`: StatefulSet of 3 `python:3.14-slim` pods, one per zone
(`topologySpreadConstraints`), each with its own 1 Gi EBS volume. Needs
`enable_ebs_csi = true`.

```bash
kubectl apply -k manifests/pyapp
```

`manifests/prescaling-demo`: a Deployment and an HPA with prescaling
annotations. See [docs/prescaling.md](docs/prescaling.md).

`manifests/media-app`: the `media-app` namespace and service account, and a
Job that checks the workload's S3 access (reads `published/`; writes and
other prefixes denied). See
[docs/storage-and-iam.md](docs/storage-and-iam.md).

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
kubectl delete -k manifests/media-app
kubectl get nodeclaims              # wait until empty (consolidation)
cd live/lab/us-east-1/dev
terragrunt run-all destroy          # platform, workloads/* -> eks -> network/*, storage/*
```

`run-all destroy` from the environment also deletes the buckets under
`storage/`, objects included (`force_destroy` is on in dev). To keep the
data, destroy only the cluster: run it from `clusters/media-app` instead.

The account's state bucket (`_global/bootstrap`) is never destroyed.

**Cost.** The EKS control plane, NAT gateway and EC2 nodes are billed hourly.
Destroy the clusters when not in use; the VPCs cost nothing without the NAT
gateway.

If a destroy stops halfway (an orphaned ENI blocking a security group, for
example), `run-all destroy` can fail on a unit that has state but no
outputs. Destroy the remaining units one at a time instead, from the bottom
up: `clusters/media-app/eks`, then `network/internal` and `network/external`.

## More

- [docs/prescaling.md](docs/prescaling.md): how prescaling works and how to try it
- [docs/storage-and-iam.md](docs/storage-and-iam.md): buckets, per-workload IAM roles, prefixes
- [docs/releases.md](docs/releases.md): module releases and the exporter image
- [docs/terraform-without-terragrunt.md](docs/terraform-without-terragrunt.md): the same layout in plain Terraform
- [docs/roadmap.md](docs/roadmap.md): what the next version of the layout may change
