include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "unit" {
  path = "${get_repo_root()}/live/_units/platform.hcl"
}

inputs = {
  # Cost switches (all off in the module). Flip and re-apply this unit.
  enable_karpenter  = true  # keep in step with dedicated_system_nodes in ../cluster.hcl
  enable_ebs_csi    = false # needed by the pyapp demo (PVCs)
  enable_fluent_bit = false
  enable_prescaling = true # wants Karpenter

  # Karpenter: arm64 nodes for app pods, Spot preferred
  karpenter_capacity_types   = ["spot", "on-demand"]
  karpenter_max_instance_cpu = 4
  karpenter_cpu_limit        = 8

  # Prescaling (raise HPA floors before predictable peaks)
  prescaling_timezone           = "Europe/Lisbon"
  prescaling_exporter_image_tag = "0.1.0"
  prescaling_events = [
    # { name = "cup-final", start = "2026-12-18T19:00:00Z", end = "2026-12-18T23:30:00Z", multiplier = 3 },
  ]
}
