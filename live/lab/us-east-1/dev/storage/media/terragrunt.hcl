# ---------------------------------------------------------------------------------------------------------------------
# TERRAGRUNT CONFIGURATION
# ---------------------------------------------------------------------------------------------------------------------

# Include the root configuration: remote state and the AWS provider, common to every unit.
include "root" {
  path = find_in_parent_folders("root.hcl")
}

# Include the envcommon configuration for the component: settings common to it across all environments.
include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/s3-bucket.hcl"
  expose = true
}

# Configure the version of the module to use in this environment. dev runs the modules in this checkout; other
# environments pin a release, promoted one environment at a time (docs/releases.md):
#   source = "${include.envcommon.locals.base_source_url}?ref=modules-v1.0.0"
terraform {
  source = include.envcommon.locals.local_source_url
}

# Media files. Named after the data, not after an application: media-app
# reads it, another application will write it. Each one gets its own access
# in clusters/<cluster>/workloads/<workload>/.
#
# Keys are organized by stage of the data (docs/storage-and-iam.md):
#   incoming/   originals as uploaded        written by the ingest app
#   published/  ready to serve               read by media-app
#   tmp/        scratch, partial work        expires after 1 day
inputs = {
  versioning              = true
  noncurrent_version_days = 30

  expire_prefixes = {
    "tmp/" = 1
  }

  # Lab only: lets "destroy everything" remove the bucket with its objects
  force_destroy = true
}
