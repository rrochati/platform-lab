# --- Cluster ----------------------------------------------------------------

variable "cluster_name" {
  type = string
}

variable "addon_versions" {
  description = "Add-on versions by add-on name (aws-ebs-csi-driver, fluent-bit, metrics-server); other keys are ignored. A missing add-on gets the most recent version compatible with the cluster."
  type        = map(string)
  default     = {}
}

variable "dedicated_system_nodes" {
  description = "Whether the cluster's system node group is tainted against workloads (only used for a sanity check)."
  type        = bool
  default     = false
}

variable "node_subnet_ids" {
  description = "Subnets for Karpenter nodes."
  type        = list(string)
}

variable "node_security_group_ids" {
  description = "Security groups for Karpenter nodes (the cluster's node security group)."
  type        = list(string)
}

variable "zones" {
  description = "AZs Karpenter may launch nodes in."
  type        = list(string)
}

variable "tags" {
  description = "Tags for AWS resources and Karpenter-launched instances."
  type        = map(string)
  default     = {}
}

# --- Switches (all off by default) -----------------------------------------

variable "enable_karpenter" {
  description = "Karpenter autoscaling. Pair with dedicated_system_nodes on the cluster."
  type        = bool
  default     = false
}

variable "enable_ebs_csi" {
  description = "EBS CSI driver + default gp3 StorageClass. Needed for PVCs."
  type        = bool
  default     = false
}

variable "enable_fluent_bit" {
  description = "Fluent Bit shipping container logs to CloudWatch Logs (billed per GB ingested)."
  type        = bool
  default     = false
}

variable "enable_prescaling" {
  description = "Prescaling: metrics-server, Prometheus, prometheus-adapter and the prescaling exporter."
  type        = bool
  default     = false
}

# --- Karpenter --------------------------------------------------------------

variable "karpenter_version" {
  description = "Karpenter Helm chart version (1.15.x supports Kubernetes up to 1.37)."
  type        = string
  default     = "1.15.3"
}

variable "karpenter_capacity_types" {
  type    = list(string)
  default = ["spot", "on-demand"]
}

variable "karpenter_max_instance_cpu" {
  type    = number
  default = 4
}

variable "karpenter_cpu_limit" {
  type    = number
  default = 8
}

# --- Logging ------------------------------------------------------------------

variable "log_retention_days" {
  type    = number
  default = 7
}

# --- Prescaling ---------------------------------------------------------------

variable "prescaling_timezone" {
  type    = string
  default = "Europe/Lisbon"
}

variable "prescaling_events" {
  description = "Special events; see modules/prescaling for the format."
  type = list(object({
    name       = string
    start      = string
    end        = string
    multiplier = number
  }))
  default = []
}

variable "prescaling_exporter_image_repository" {
  type    = string
  default = "ghcr.io/rrochati/prescaling-exporter"
}

variable "prescaling_exporter_image_tag" {
  type    = string
  default = "0.1.0"
}

variable "prometheus_chart_version" {
  type    = string
  default = "29.47.2"
}

variable "prometheus_adapter_chart_version" {
  type    = string
  default = "5.3.0"
}
