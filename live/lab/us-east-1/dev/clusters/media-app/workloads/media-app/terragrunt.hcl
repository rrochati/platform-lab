# ---------------------------------------------------------------------------------------------------------------------
# TERRAGRUNT CONFIGURATION
# ---------------------------------------------------------------------------------------------------------------------

# Include the root configuration: remote state and the AWS provider, common to every unit.
include "root" {
  path = find_in_parent_folders("root.hcl")
}

# Include the envcommon configuration for the component: settings common to it across all environments.
include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/workload-identity.hcl"
  expose = true
}

# Configure the version of the module to use in this environment. dev runs the modules in this checkout; other
# environments pin a release, promoted one environment at a time (docs/releases.md):
#   source = "${include.envcommon.locals.base_source_url}?ref=modules-v1.0.0"
terraform {
  source = include.envcommon.locals.local_source_url
}

# Buckets this workload uses
dependency "media_bucket" {
  config_path = "${dirname(find_in_parent_folders("env.hcl"))}/storage/media"

  mock_outputs = {
    bucket_arn = "arn:aws:s3:::mock-bucket"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

inputs = {
  # Pods running as this service account get the role (manifests/media-app)
  namespace       = "media-app"
  service_account = "media-app"

  # Consumer: reads what is ready to serve, nothing else
  s3_buckets = [
    { arn = dependency.media_bucket.outputs.bucket_arn, prefix = "published/", access = "read" },
  ]
}
