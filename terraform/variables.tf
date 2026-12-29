variable "project_id" {
  description = "GCP project ID where the GKE cluster will be created"
  type        = string

  validation {
    condition     = var.project_id != "your-gcp-project-id" && can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "Set project_id to a valid GCP project ID (not the placeholder \"your-gcp-project-id\")."
  }
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "europe-west3"

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+$", var.region))
    error_message = "region must be a valid GCP region name (for example, \"europe-west3\")."
  }
}

variable "zone" {
  description = "GCP zone for the zonal GKE cluster (cheaper for labs)"
  type        = string
  default     = "europe-west3-a"

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+-[a-z]$", var.zone))
    error_message = "zone must be a valid GCP zone name (for example, \"europe-west3-a\")."
  }
}

variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
  default     = "visitor-counter-gke"

  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,33}[a-z0-9])?$", var.cluster_name))
    error_message = "cluster_name must start with a lowercase letter, contain only lowercase letters, numbers, or hyphens, end with a letter or number, and be at most 35 characters."
  }
}

variable "machine_type" {
  description = "Compute Engine machine type for GKE nodes"
  type        = string
  default     = "e2-medium"
}

variable "node_count" {
  description = "Number of nodes in the node pool"
  type        = number
  default     = 1

  validation {
    condition     = var.node_count >= 1 && floor(var.node_count) == var.node_count
    error_message = "node_count must be an integer greater than or equal to 1."
  }
}

variable "disk_size_gb" {
  description = "Boot disk size in GB for each GKE node"
  type        = number
  default     = 30

  validation {
    condition     = var.disk_size_gb >= 20 && floor(var.disk_size_gb) == var.disk_size_gb
    error_message = "disk_size_gb must be an integer greater than or equal to 20."
  }
}

variable "disk_type" {
  description = "Boot disk type for each GKE node"
  type        = string
  default     = "pd-balanced"

  validation {
    condition     = contains(["pd-standard", "pd-balanced", "pd-ssd"], var.disk_type)
    error_message = "disk_type must be one of \"pd-standard\", \"pd-balanced\", or \"pd-ssd\"."
  }
}

variable "network" {
  description = "VPC network name or self_link for the GKE cluster"
  type        = string
  default     = "default"
}

variable "subnetwork" {
  description = "Subnetwork name or self_link for the GKE cluster"
  type        = string
  default     = "default"
}
