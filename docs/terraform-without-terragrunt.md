# The same layout in plain Terraform

This repository uses Terragrunt for the `live/` tree. This page describes how
the same layout works with Terraform alone, and what that costs, in case
adding a tool is not an option.

## What stays the same

- `modules/` is unchanged. Modules don't know who calls them.
- The `live/<account>/<region>/<env>/...` tree is the same, with one state per
  unit.
- Module releases (`modules-vX.Y.Z` tags) work the same way.

## What a unit looks like

Each leaf folder becomes a complete root module. Using the eks unit of
`live/lab/us-east-1/dev/clusters/media-app/eks/` as an example, four files:

`backend.tf`. The key must be written by hand and kept unique:

```hcl
terraform {
  backend "s3" {
    bucket       = "platform-lab-tfstate-<account-id>-us-east-1"
    key          = "lab/us-east-1/dev/clusters/media-app/eks/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

`providers.tf`:

```hcl
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project       = "platform-lab"
      Environment   = "dev"
      Cluster       = "platform-lab-dev-media-app"
      ManagedBy     = "terraform"
      TerraformPath = "live/lab/us-east-1/dev/clusters/media-app/eks"
    }
  }
}
```

`main.tf`. The `terraform_remote_state` block replaces Terragrunt's
`dependency`, and the module source is fixed in the file:

```hcl
data "terraform_remote_state" "network" {
  backend = "s3"
  config = {
    bucket = "platform-lab-tfstate-<account-id>-us-east-1"
    key    = "lab/us-east-1/dev/network/internal/terraform.tfstate"
    region = "us-east-1"
  }
}

module "eks_cluster" {
  source = "../../../../../../../modules/eks-cluster"
  # prod: source = "git::https://github.com/rrochati/platform-lab.git//modules/eks-cluster?ref=modules-v1.0.0"

  name                     = "platform-lab-dev-media-app"
  kubernetes_version       = var.kubernetes_version
  vpc_id                   = data.terraform_remote_state.network.outputs.vpc_id
  control_plane_subnet_ids = data.terraform_remote_state.network.outputs.private_subnet_ids
  node_subnet_ids          = data.terraform_remote_state.network.outputs.node_subnet_ids
  dedicated_system_nodes   = var.dedicated_system_nodes
  # ...
}

output "cluster_name" { value = module.eks_cluster.cluster_name }
# ...one output per value other units read
```

`variables.tf` and `terraform.tfvars` hold what Terragrunt reads from
`cluster.hcl`.

The `platform` unit adds a `providers.tf` with the kubernetes and helm
providers configured from the eks unit's remote state.

## Running it

```bash
cd live/lab/us-east-1/dev/network/internal       && terraform init && terraform apply
cd ../external                                   && terraform init && terraform apply
cd ../../clusters/media-app/eks                  && terraform init && terraform apply
cd ../platform                                   && terraform init && terraform apply
```

Destroy runs in reverse order, by hand. Nothing stops you from destroying the
network while a cluster still uses it.

Values shared by many units (project, account ID, region, CIDRs) can live in
a shared `*.tfvars` passed with `-var-file`, but every unit still has to
declare every variable it receives, and Terraform warns about the ones it
doesn't use.

## Comparison

| | Terragrunt (this repo) | Plain Terraform |
|---|---|---|
| Files per unit | 1 (`terragrunt.hcl`, ~10 lines) | 4–5 (backend, providers, main, variables, tfvars) |
| State key | derived from the folder path | written by hand, copy-paste risk |
| Shared settings | inherited from `account/region/env/cluster.hcl` | repeated, or a shared `-var-file` |
| Cross-unit data | `dependency` blocks, with mocks for plan | `terraform_remote_state` and hand-written outputs |
| Apply order | `run-all` follows the dependency graph | manual, in the right order |
| Module version per env | one line in `env.hcl` | the `source` line in every unit of the env |
| Extra tooling | Terragrunt binary | none |
| Debugging | generated files in `.terragrunt-cache` | what you see is what runs |

## When plain Terraform is the better choice

- A handful of units that rarely change, where the repetition is small.
- Teams or CI systems that can only run `terraform` (some managed runners).
- A first contact with Terraform, where one less layer helps.

With several accounts, regions, environments and clusters, the repetition
grows with every new folder. That growth is why this repository uses
Terragrunt.

## Moving between the two

Both layouts use the same modules and the same tree, and state keys can be
made identical. Moving a unit means writing its four files with the same
backend key and running `terraform init`. The state doesn't move.
