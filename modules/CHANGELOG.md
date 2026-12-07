# Modules changelog

All modules under `modules/` are released together as `modules-vX.Y.Z`
(see [docs/releases.md](../docs/releases.md)).

## Unreleased

Planned as `modules-v1.0.0`, the first tagged release.

- `network`: VPC with private subnets per AZ, optional public subnets and
  internet gateway (`enable_public_subnets`), optional NAT gateway. New
  outputs `vpc_cidr` and `internet_access`.
- `eks-cluster`: EKS control plane, core add-ons, system node group
  with optional `CriticalAddonsOnly` taint.
- `platform-addons`: Karpenter, EBS CSI, Fluent Bit and prescaling behind
  switches.
- `karpenter`: subnets and security groups selected by ID, so a VPC can be
  shared by several clusters.
- Kubernetes and EKS add-on versions are inputs with no pinned defaults
  (set per cluster in `cluster.hcl`). Unset, they resolve to the most recent:
  `eks-cluster` `kubernetes_version` to the newest version in standard
  support; add-on versions (`eks-cluster` `addon_versions`, `ebs-storage` and
  `logging` `addon_version`, `prescaling` `metrics_server_addon_version`) to
  the newest compatible with the cluster.
- `karpenter`, `platform-addons`: Karpenter chart 1.14.3 -> 1.15.3, the line
  that supports Kubernetes 1.37.
- `prescaling`: exporter runs from a container image instead of a script in a
  ConfigMap.
- `prescaling`: kube-state-metrics enabled; Prometheus, kube-state-metrics,
  adapter and exporter pinned to the system node group
  (`run_on_system_nodes`, default true).
- `logging`: Fluent Bit tolerates `NoSchedule` taints, so it also runs on the
  tainted system node group.
- `s3-bucket` (new): private application bucket with Block Public Access,
  ACLs disabled, SSE-S3, a TLS 1.2+ bucket policy, versioning with
  noncurrent-version expiry, multipart cleanup, per-prefix expiry
  (`expire_prefixes`), optional Intelligent-Tiering and `force_destroy`.
- `workload-identity` (new): IAM role for one namespace/service account via
  EKS Pod Identity (trust limited to the account and cluster), least-privilege
  S3 access per bucket and prefix (`read`, `write`, `read-write`), optional
  extra policy.
- `network`: optional S3 gateway endpoint (`enable_s3_gateway_endpoint`) on
  every route table; output `s3_gateway_endpoint_id`.
- `state-backend`: S3 state bucket (and the legacy DynamoDB lock table, unused
  since units lock with `use_lockfile`).
