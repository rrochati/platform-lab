# --- Switches ------------------------------------------------------------------
# All off by default to cut cost and load; flip and re-apply this stack.

variable "enable_karpenter" {
  description = "Karpenter autoscaling. Pair with dedicated_system_nodes in the cluster stack."
  type        = bool
  default     = false
}

variable "enable_ebs_csi" {
  description = "EBS CSI driver + default gp3 StorageClass. Needed for PVCs (the pyapp demo)."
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

# --- Karpenter -------------------------------------------------------------

variable "karpenter_version" {
  description = "Karpenter Helm chart version (1.14.x is the LTS line supporting Kubernetes 1.36)."
  type        = string
  default     = "1.14.3"
}

variable "karpenter_capacity_types" {
  description = "Capacity types Karpenter may launch. With both, it prefers Spot."
  type        = list(string)
  default     = ["spot", "on-demand"]
}

variable "karpenter_max_instance_cpu" {
  description = "Largest instance size (vCPU) Karpenter may pick."
  type        = number
  default     = 4
}

variable "karpenter_cpu_limit" {
  description = "Total vCPU across all Karpenter nodes (cost guard)."
  type        = number
  default     = 8
}

# --- Logging -------------------------------------------------------------------

variable "log_retention_days" {
  description = "Retention for the container log group in CloudWatch Logs."
  type        = number
  default     = 7
}

# --- Prescaling ----------------------------------------------------------------

variable "prescaling_timezone" {
  description = "IANA timezone the HPA prescaling annotation times are read in."
  type        = string
  default     = "Europe/Lisbon"
}

variable "prescaling_events" {
  description = "Special events. While one is active, every prescaling HPA runs ceil(min-replicas * multiplier). start/end are RFC 3339 with an offset."
  type = list(object({
    name       = string
    start      = string
    end        = string
    multiplier = number
  }))
  default = []
}

variable "prometheus_chart_version" {
  description = "prometheus-community/prometheus Helm chart version."
  type        = string
  default     = "29.47.2"
}

variable "prometheus_adapter_chart_version" {
  description = "prometheus-community/prometheus-adapter Helm chart version."
  type        = string
  default     = "5.3.0"
}
