variable "project_id" {
  description = "GCP project the evaluation resources are created in"
  type        = string
}

variable "region" {
  description = "Region for regional resources"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Zone for zonal resources"
  type        = string
  default     = "us-central1-a"
}

variable "enable_gke" {
  description = "Whether to create the GKE cluster and its node pool. Set to false to run the package without GKE and lower its cost."
  type        = bool
  default     = true
}
