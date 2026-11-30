# platform-lab

## Layout

```
terraform/
├── bootstrap/            # S3 bucket + DynamoDB lock table for remote state (local state)
├── modules/              # reusable units: no providers, no backend
│   ├── network/          # VPC, subnets, optional NAT gateway
│   ├── eks-cluster/      # control plane, core add-ons, system node group
│   ├── karpenter/        # IAM/SQS, controller, NodePool (charts/karpenter-resources)
│   ├── ebs-storage/      # EBS CSI add-on + Pod Identity role, gp3 StorageClass
│   ├── logging/          # Fluent Bit add-on + role, CloudWatch log group
│   └── prescaling/       # metrics-server, Prometheus, adapter, exporter (charts/prescaling-exporter)
└── stacks/               # what you apply; one state each, applied in this order
    ├── common.tfvars     # account, region, project, environment (shared)
    ├── backend.hcl       # state bucket and lock table (shared)
    ├── network/          # 1. modules/network
    ├── cluster/          # 2. modules/eks-cluster; reads network's state
    └── platform/         # 3. karpenter, ebs-storage, logging, prescaling (switches); reads both
manifests/
├── pyapp/            # Demo app (kustomize), applied with kubectl / Argo CD
└── prescaling-demo/  # Deployment + HPA with prescaling annotations
```

Why three stacks:

- **No apply both changes and uses the cluster.** The platform stack's
  Kubernetes and Helm providers point at a cluster created by another state,
  so changing the network or the cluster never collides with Helm releases.
- **Smaller blast radius.** A `destroy` in `platform` removes add-ons only;
  the cluster and VPC stay.
- **Each stack reads the previous ones' outputs** with
  `terraform_remote_state`. Those outputs are the contract between them.

## Prerequisites

- Terraform >= 1.6
- AWS CLI v2 authenticated to the target account (`aws sts get-caller-identity`)
- kubectl

## 1. Configure account and region

Account-specific files are gitignored. Create them from the examples:

```bash
cp terraform/bootstrap/terraform.tfvars.example terraform/bootstrap/terraform.tfvars
cp terraform/stacks/common.tfvars.example       terraform/stacks/common.tfvars
cp terraform/stacks/backend.hcl.example         terraform/stacks/backend.hcl
for s in network cluster platform; do
  cp terraform/stacks/$s/terraform.tfvars.example terraform/stacks/$s/terraform.tfvars
done
```

Set `aws_account_id` and `aws_region` in `bootstrap/terraform.tfvars`,
`stacks/common.tfvars` and `stacks/backend.hcl` (the bucket name embeds both).
Every provider uses `allowed_account_ids`, so Terraform refuses to run against
any other account.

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
terraform output -raw backend_hcl   # matches terraform/stacks/backend.hcl
```

The bucket is versioned, encrypted, TLS-only and blocks public access. The
bucket and table have `prevent_destroy` set.

## 3. Create the stacks

Each stack uses the same two commands, run from its own directory:

```bash
terraform init -backend-config=../backend.hcl
terraform apply -var-file=../common.tfvars
```

In order:

```bash
cd terraform/stacks/network  && terraform init -backend-config=../backend.hcl && terraform apply -var-file=../common.tfvars
cd ../cluster                && terraform init -backend-config=../backend.hcl && terraform apply -var-file=../common.tfvars
$(terraform output -raw configure_kubectl)
kubectl get nodes
cd ../platform               && terraform init -backend-config=../backend.hcl && terraform apply -var-file=../common.tfvars
```

The network takes ~3 minutes, the cluster ~15, the platform depends on the
switches.

## What gets created

| Stack | Resources |
|---|---|
| `network` | VPC in `us-east-1a/b/c`: private /20 and public /24 subnets; nodes in the public subnets unless the NAT gateway is on (see [Cost switches](#cost-switches)) |
| `cluster` | EKS control plane (Kubernetes 1.36) with public + private API endpoint; add-ons vpc-cni, kube-proxy, coredns, eks-pod-identity-agent; **system node group**: 1× `t4g.medium` (arm64) |
| `platform` | Optional, each behind a switch: **Karpenter** (Helm, v1.14 LTS) with one `NodePool` (arm64, Spot preferred with on-demand fallback, c/m/r/t families, ≤4 vCPU per node, 8 vCPU total cap, zones a/b/c, consolidation after 1 min); **EBS CSI** + default `gp3` StorageClass (encrypted, `WaitForFirstConsumer`); **Fluent Bit** → CloudWatch Logs `/aws/eks/<cluster>/containers` (7-day retention); **prescaling** (see [Prescaling](#prescaling)) |

With `dedicated_system_nodes = true` (cluster stack) the system node group is
tainted `CriticalAddonsOnly` and runs only Karpenter, CoreDNS and the EBS CSI
controller. Without it, the system node group runs everything.

## 4. Deploy the demo app

`manifests/pyapp`: StatefulSet of 3 `python:3.14-slim` pods (python + bash),
one per zone via `topologySpreadConstraints` (`maxSkew: 1`, `minDomains: 3`),
each with its own 1 Gi EBS volume in its zone. Needs `enable_ebs_csi = true`.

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
kube-proxy, coredns, eks-pod-identity-agent) always run. Each switch lives in
the `terraform.tfvars` of its stack:

| Stack      | Variable                 | Adds when `true`                                                  |
|------------|--------------------------|-------------------------------------------------------------------|
| `network`  | `enable_nat_gateway`     | NAT gateway; nodes move to the private subnets                    |
| `cluster`  | `dedicated_system_nodes` | `CriticalAddonsOnly` taint on the system node group (use with Karpenter) |
| `platform` | `enable_karpenter`       | Karpenter, its NodePool, IAM roles and SQS queue                  |
| `platform` | `enable_ebs_csi`         | EBS CSI add-on, its IAM role, default `gp3` StorageClass          |
| `platform` | `enable_fluent_bit`      | Fluent Bit add-on, its IAM role, CloudWatch log group             |
| `platform` | `enable_prescaling`      | metrics-server, Prometheus, prometheus-adapter, prescaling exporter |

Or for one run, from the stack's directory:

```bash
terraform apply -var-file=../common.tfvars -var enable_karpenter=true -var enable_ebs_csi=true
```

With the defaults:

- **No NAT gateway**: nodes run in the public subnets with public IPs so they
  can pull images. The node security group still blocks inbound traffic from
  the internet. After changing `enable_nat_gateway`, apply `network` and then
  `cluster`: the system node group is replaced in the other subnets, and
  Karpenter follows the discovery tag on its next launch.
- **No Karpenter**: leave `dedicated_system_nodes` off so the system node
  group runs everything. Scale it with `system_node_desired_size`. The
  platform stack warns when the two disagree.
- **No EBS CSI**: PVCs stay `Pending`, so the pyapp demo needs
  `enable_ebs_csi = true`.

Before switching an add-on off again:

- **Karpenter**: delete workloads first and wait for `kubectl get nodeclaims`
  to be empty, or its EC2 instances are left running outside Terraform.
- **EBS CSI**: delete PVCs first (`kubectl delete -k manifests/pyapp`), or the
  EBS volumes are orphaned.
- **Fluent Bit**: the log group and its logs are deleted.

## Prescaling

Reactive autoscaling (HPA + Karpenter) needs 1–6 minutes to add capacity:
metrics lag, HPA sync, node launch, pod startup. That is too slow for a
predictable spike such as a important kick-off. Prescaling raises an HPA's floor
before the spike, the way an app prepares for its predictable peak.

```
HPA annotations ─┐
                 ├─> prescaling-exporter ─> Prometheus ─> prometheus-adapter ─> HPA (External metric)
prescaling_events┘   prescaling_min_replicas              external.metrics.k8s.io
```

- **Daily window** per HPA, as annotations (times in `prescaling_timezone`;
  `end` before `start` crosses midnight):

  ```yaml
  metadata:
    annotations:
      prescaling.platform-lab.io/min-replicas: "6"
      prescaling.platform-lab.io/start: "19:30"
      prescaling.platform-lab.io/end: "23:30"
  ```

- **External metric** on the same HPA. `hpa_name` must be the HPA's own name:

  ```yaml
  - type: External
    external:
      metric:
        name: prescaling_min_replicas
        selector: { matchLabels: { hpa_name: web } }
      target: { type: AverageValue, averageValue: "1" }
  ```

  With `AverageValue: 1`, desiredReplicas equals the metric. The exporter
  publishes 0 outside the window, `min-replicas` inside it. The HPA takes
  the max across metrics, so CPU scaling works as before, and 0 never scales
  anything down. (The media app's original toggles the metric between 10 and 11
  against a target of 10, which grows about 10% per HPA sync; publishing the
  floor directly reaches it in one step.)

- **Special events** multiply every floor, inside or outside the daily
  window, while they run. The highest multiplier wins when events overlap.
  Set them in the platform stack's `terraform.tfvars` and apply it. The exporter re-reads them from
  a ConfigMap, so they take effect in 1–2 minutes without a restart:

  ```hcl
  prescaling_events = [
    { name = "cup-final", start = "2026-12-18T19:00:00Z", end = "2026-12-18T23:30:00Z", multiplier = 3 },
  ]
  ```

**How the floor combines with CPU.** At any moment the HPA runs
`max(CPU recommendation, floor)`, capped at `maxReplicas`. Only the floor
changes:

| Mode | Floor (`web`, `min-replicas: "6"`) |
|---|---|
| Outside the daily window | 0, so CPU decides alone |
| Inside the daily window | `min-replicas` = 6 |
| Special event running | `ceil(min-replicas × multiplier)`, e.g. `ceil(6 × 3)` = 18 |

The multiplier applies to the annotation's `min-replicas`, never to the CPU
recommendation. Multiplying CPU would amplify noise; the floor stays a fixed,
predictable number. CPU keeps working on top of it. During the event above:

| Traffic | CPU wants | Floor | Replicas |
|---|---|---|---|
| Still low | 4 | 18 | 18 |
| Bigger than expected | 20 | 18 | 20 |

If the app already runs above the floor when a window or event starts (say 10
replicas at 19:30), nothing changes: prescaling only raises the floor, it
never scales an app down. `ceil` rounds up (`ceil(6 × 1.2)` = 8) because
missing a replica costs more than an extra one.

**How an event reaches the exporter.**

1. Edit `prescaling_events` in `terraform/stacks/platform/terraform.tfvars`
   and apply the platform stack.
2. Helm updates the `prescaling-events` ConfigMap in `monitoring`. This is the
   only object that changes.
3. The kubelet refreshes the mounted file `/etc/prescaling/events.json`
   (up to ~1 minute). The pod does not restart.
4. The exporter re-reads the file on every scrape. If the file is invalid, it
   ignores the events and keeps the daily windows working.

**Lead time.** Start a window before the expected peak by at least
Prometheus scrape (15 s) + adapter/HPA sync (~30 s) + Karpenter node launch
(~1 min) + pod startup.

**Failure modes.** If the exporter or Prometheus is down, the metric goes
missing; the HPA then keeps scaling up on CPU but never scales down, so
capacity is held, not lost. A bad events file is ignored (daily prescaling
continues). Bad annotations on an HPA show up as
`prescaling_annotation_error{hpa_namespace,hpa_name}` and in the exporter log.

### Try it

```bash
# platform/terraform.tfvars: enable_prescaling = true, enable_karpenter = true
# cluster/terraform.tfvars:  dedicated_system_nodes = true
cd terraform/stacks/cluster  && terraform apply -var-file=../common.tfvars
cd ../platform               && terraform apply -var-file=../common.tfvars
cd ../../..
kubectl apply -k manifests/prescaling-demo

# Open a window that starts now (times in prescaling_timezone)
kubectl -n demo annotate hpa web --overwrite \
  prescaling.platform-lab.io/start="$(TZ=Europe/Lisbon date +%H:%M)" \
  prescaling.platform-lab.io/end="$(TZ=Europe/Lisbon date -v+30M +%H:%M)"

kubectl get --raw "/apis/external.metrics.k8s.io/v1beta1/namespaces/demo/prescaling_min_replicas?labelSelector=hpa_name%3Dweb"
kubectl -n demo get hpa web -w     # replicas 2 -> 6 within ~1 minute
kubectl get nodeclaims             # Karpenter adding capacity
```

Exporter metrics directly:

```bash
kubectl -n monitoring port-forward svc/prescaling-exporter 9100 &
curl -s localhost:9100/metrics | grep -v '^#'
```

Exporter unit tests (standard library only):

```bash
cd terraform/modules/prescaling/charts/prescaling-exporter && python3 -m unittest discover -s tests
```

## Destroying

Karpenter-launched EC2 instances and the app's EBS volumes are not in
Terraform state. Remove the app first, then destroy the stacks in reverse
order:

```bash
kubectl delete -k manifests/pyapp   # PVCs/EBS volumes are deleted with it
kubectl delete -k manifests/prescaling-demo
kubectl get nodeclaims              # wait until empty (consolidation)
cd terraform/stacks/platform && terraform destroy -var-file=../common.tfvars
cd ../cluster                && terraform destroy -var-file=../common.tfvars
cd ../network                && terraform destroy -var-file=../common.tfvars
```

## Cost note

EKS control plane, NAT gateway and EC2 nodes are billed hourly. Destroy the
`platform` and `cluster` stacks when not in use; the `network` stack costs
nothing without the NAT gateway.
