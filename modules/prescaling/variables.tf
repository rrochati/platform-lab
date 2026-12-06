variable "cluster_name" {
  type = string
}

variable "metrics_server_addon_version" {
  description = "metrics-server add-on version. null: the most recent version compatible with the cluster's Kubernetes version."
  type        = string
  default     = null
}

variable "install_metrics_server" {
  description = "Install the metrics-server EKS add-on. Turn off if the cluster already runs one."
  type        = bool
  default     = true
}

variable "run_on_system_nodes" {
  description = "Run Prometheus, kube-state-metrics, prometheus-adapter and the exporter on the system node group (label role=system, CriticalAddonsOnly toleration) instead of Karpenter Spot nodes."
  type        = bool
  default     = true
}

variable "namespace" {
  description = "Namespace for Prometheus, prometheus-adapter and the exporter."
  type        = string
  default     = "monitoring"
}

variable "exporter_image_repository" {
  description = "Container image of the prescaling exporter (apps/prescaling-exporter)."
  type        = string
  default     = "ghcr.io/rrochati/prescaling-exporter"
}

variable "exporter_image_tag" {
  description = "Exporter image tag. Pin a released version (prescaling-exporter-vX.Y.Z tag -> image X.Y.Z)."
  type        = string
  default     = "0.1.0"
}

variable "timezone" {
  description = "IANA timezone the HPA prescaling annotation times are read in."
  type        = string
  default     = "Europe/Lisbon"
}

variable "events" {
  description = "Special events. While one is active, every prescaling HPA runs ceil(min-replicas * multiplier). start/end are RFC 3339 with an offset."
  type = list(object({
    name       = string
    start      = string
    end        = string
    multiplier = number
  }))
  default = []

  validation {
    condition = alltrue([for e in var.events :
      can(regex("(Z|[+-][0-9]{2}:[0-9]{2})$", e.start)) && can(regex("(Z|[+-][0-9]{2}:[0-9]{2})$", e.end)) &&
      timecmp(e.start, e.end) < 0 && e.multiplier > 0
    ])
    error_message = "Each event needs RFC 3339 start < end with a UTC offset, and multiplier > 0."
  }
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

variable "tags" {
  description = "Tags for AWS resources."
  type        = map(string)
  default     = {}
}
