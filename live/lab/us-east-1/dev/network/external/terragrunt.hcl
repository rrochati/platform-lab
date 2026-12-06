# ---------------------------------------------------------------------------------------------------------------------
# TERRAGRUNT CONFIGURATION
# ---------------------------------------------------------------------------------------------------------------------

# Include the root configuration: remote state and the AWS provider, common to every unit.
include "root" {
  path = find_in_parent_folders("root.hcl")
}

# Include the envcommon configuration for the component: settings common to it across all environments.
include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/network.hcl"
  expose = true
}

# Configure the version of the module to use in this environment. dev runs the modules in this checkout; other
# environments pin a release, promoted one environment at a time (docs/releases.md):
#   source = "${include.envcommon.locals.base_source_url}?ref=modules-v1.0.0"
terraform {
  source = include.envcommon.locals.local_source_url
}
