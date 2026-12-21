resource "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.zone

  # Allow terraform destroy to delete the cluster without manual edits
  deletion_protection = false

  # Manage nodes in a separate node pool
  remove_default_node_pool = true
  initial_node_count       = 1
}

resource "google_container_node_pool" "primary_nodes" {
  name       = "${var.cluster_name}-pool"
  location   = var.zone
  cluster    = google_container_cluster.primary.name
  node_count = var.node_count

  node_config {
    machine_type = var.machine_type
    disk_size_gb = 30
    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform"
    ]
  }
}
