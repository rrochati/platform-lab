# ---------------------------------------------------------------------------------------------------------------------
# TERRAGRUNT CONFIGURATION
# ---------------------------------------------------------------------------------------------------------------------

# Include the root configuration: remote state and the AWS provider, common to every unit.
include "root" {
  path = find_in_parent_folders("root.hcl")
}

# Include the envcommon configuration for the component: settings common to it across all environments.
include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/platform.hcl"
  expose = true
}

# Configure the version of the module to use in this environment. dev runs the modules in this checkout; other
# environments pin a release, promoted one environment at a time (docs/releases.md):
#   source = "${include.envcommon.locals.base_source_url}?ref=modules-v1.0.0"
terraform {
  source = include.envcommon.locals.local_source_url
}

inputs = {
  # Cost switches (all off in the module). Flip and re-apply this unit.
  enable_karpenter  = true  # keep in step with dedicated_system_nodes in ../cluster.hcl
  enable_ebs_csi    = false # needed by the pyapp demo (PVCs)
  enable_fluent_bit = true  # container logs -> CloudWatch /aws/eks/<cluster>/containers
  enable_prescaling = true  # requires Karpenter

  # Karpenter: arm64 nodes for app pods, Spot preferred
  karpenter_capacity_types   = ["spot", "on-demand"]
  karpenter_max_instance_cpu = 4
  karpenter_cpu_limit        = 8

  # Prescaling (raise HPA floors before predictable peaks)
  prescaling_timezone           = "Europe/Lisbon"
  prescaling_exporter_image_tag = "0.1.0"
  # RFC 3339 with an offset. Lisbon is UTC+00:00 in winter, UTC+01:00 in summer.
  prescaling_events = [
    { name = "live-test", start = "2026-12-04T20:30:00+00:00", end = "2026-12-04T21:00:00+00:00", multiplier = 3 },
  ]
}
