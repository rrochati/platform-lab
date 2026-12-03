# Roadmap

Ideas for the next version of the layout. Nothing here is implemented yet.

## Rename `live/` to `aws/`

The root of the configuration tree would name the provider instead of the
role:

```
aws/<account>/<region>/<env>/...
github/<org>/...          # repositories, teams, branch protection
cloudflare/<zone>/...     # DNS, if it moves out of Route 53
```

Each provider keeps its own hierarchy and its own `root.hcl`. Better done
early: every state key contains the path, so a rename after real
environments exist means moving their state objects (or re-importing).

**Work:** rename the folder; update `context.hcl` (`live_dir`), the
`find_in_parent_folders`/`get_repo_root` paths in units and templates, the
CI path filters, and the docs. Fresh state, or copy each state object to its
new key before the first plan.

## Evaluate Terragrunt stacks

Recent Terragrunt versions add **stacks** (`terragrunt.stack.hcl`): a stack
file declares the units of, for example, a cluster, and Terragrunt generates
them from templates in a catalog. That is the native form of what
`live/_units/` and `live/context.hcl` do by hand today.

**Before deciding:**

- Upgrade Terragrunt (this repo targets v0.58; stacks and the new
  `run --all` CLI need a much newer release) and check what changed in
  `include`, `dependency` and `read_terragrunt_config`.
- Prototype one cluster (`eks` + `platform`) as a stack next to the current
  tree, with the same state keys, and compare plans: they must show no
  changes.
- Decide where the unit templates live: in this repo (`catalog/`), or in a
  separate catalog repository versioned like the modules.

**Done when:** a cluster is declared by one stack file plus its
`cluster.hcl`, `_units/` and `context.hcl` are gone or much smaller, and
`docs/` describes the new flow.

## Make `external` the edge VPC

Today the names are inverted: `internal` reaches the internet (nodes in
public subnets, no NAT, to keep the lab cheap) and `external` has no internet
access. The target:

- `external` gets the public subnets, the internet gateway and a NAT gateway
  (or an egress firewall), and hosts the public load balancers.
- A transit gateway connects the two VPCs; `internal` sends `0.0.0.0/0`
  through it, so egress is centralized in `external`.
- `internal` drops its public subnets (`enable_public_subnets = false`) and
  its nodes move to the private subnets.

The CIDRs (10.0.0.0/16 and 10.1.0.0/16) already don't overlap. A NAT gateway
and transit gateway attachments are billed hourly, so this waits until the
lab needs it.

## Also pending

- Publish the first exporter image (`prescaling-exporter-v0.1.0`) and make
  the GHCR package public.
- Tag the first module release (`modules-v1.0.0`) once dev has run it.
- Retire the DynamoDB lock table in `state-backend` (unused since units lock
  with `use_lockfile`).
