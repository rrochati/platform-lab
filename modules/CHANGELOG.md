# Modules changelog

All modules under `modules/` are released together as `modules-vX.Y.Z`
(see [docs/releases.md](../docs/releases.md)).

## Unreleased

Planned as `modules-v1.0.0`, the first tagged release.

- `network`: VPC with public and private subnets per AZ, optional NAT gateway.
- `eks-cluster`: EKS control plane, pinned core add-ons, system node group
  with optional `CriticalAddonsOnly` taint.
- `platform-addons`: Karpenter, EBS CSI, Fluent Bit and prescaling behind
  switches.
- `karpenter`: subnets and security groups selected by ID, so a VPC can be
  shared by several clusters.
- `ebs-storage`, `logging`, `prescaling`: EKS add-on versions pinned
  (no `most_recent`).
- `prescaling`: exporter runs from a container image instead of a script in a
  ConfigMap.
- `state-backend`: S3 state bucket (and the legacy DynamoDB lock table, unused
  since units lock with `use_lockfile`).
