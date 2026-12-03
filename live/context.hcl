# Works out where a unit sits in the tree and loads its configuration:
#
#   live/<account>/<region>/<env>/<unit>[/<name>]              e.g. dev/network/internal
#   live/<account>/<region>/<env>/clusters/<cluster>/<unit>    e.g. dev/clusters/media-app/eks
#
# Read by root.hcl and by the unit templates in _units/. It is built from the
# unit's own directory (get_original_terragrunt_dir), so it resolves the same
# way no matter which file reads it.

locals {
  live_dir  = "${get_repo_root()}/live"
  unit_path = trimprefix(get_original_terragrunt_dir(), "${local.live_dir}/")
  parts     = split("/", local.unit_path)

  account_dir = "${local.live_dir}/${local.parts[0]}"
  region_dir  = "${local.account_dir}/${local.parts[1]}"
  env_dir     = "${local.region_dir}/${local.parts[2]}"
  in_cluster  = length(local.parts) > 4 && try(local.parts[3], "") == "clusters"
  cluster_dir = "${local.env_dir}/clusters/${try(local.parts[4], "-")}"

  # --- Configuration, from the most general to the most specific ----------
  common        = read_terragrunt_config("${local.live_dir}/common.hcl").locals
  account       = read_terragrunt_config("${local.account_dir}/account.hcl").locals
  account_local = read_terragrunt_config("${local.account_dir}/account.local.hcl").locals # gitignored
  region        = read_terragrunt_config("${local.region_dir}/region.hcl").locals
  env           = read_terragrunt_config("${local.env_dir}/env.hcl").locals
  cluster       = local.in_cluster ? read_terragrunt_config("${local.cluster_dir}/cluster.hcl", { locals = null }).locals : null

  # --- Naming ---------------------------------------------------------------
  # EKS clusters, IAM roles and log groups are unique per account and region,
  # so names carry the environment and the cluster: platform-lab-dev-media-app.
  name_prefix  = "${local.common.project}-${local.env.environment}"
  cluster_name = local.in_cluster ? "${local.name_prefix}-${local.parts[4]}" : null

  # One state bucket per account (created by <account>/_global/bootstrap)
  state_bucket = "${local.common.project}-tfstate-${local.account_local.account_id}-${local.account.state_region}"

  # --- Module source --------------------------------------------------------
  # "local": modules from this checkout (an environment that iterates on them).
  # Anything else is a git tag, e.g. "modules-v1.2.0" (see docs/releases.md).
  modules_version = local.env.modules_version
  module_prefix   = local.modules_version == "local" ? "${get_repo_root()}/modules//" : "git::${local.common.modules_repo}//modules/"
  module_suffix   = local.modules_version == "local" ? "" : "?ref=${local.modules_version}"

  tags = merge(
    {
      Project       = local.common.project
      Environment   = local.env.environment
      ManagedBy     = "terragrunt"
      TerraformPath = "live/${local.unit_path}"
    },
    local.in_cluster ? { Cluster = local.cluster_name } : {},
  )
}
