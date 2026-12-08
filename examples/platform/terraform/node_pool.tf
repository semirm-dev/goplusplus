resource "google_container_node_pool" "workers" {
  name           = "${var.cluster_name}-workers"
  location       = google_container_cluster.primary.location
  node_locations = var.node_zones
  cluster        = google_container_cluster.primary.id

  # Per zone. Not node_count: that one fights the autoscaler on every apply
  initial_node_count = 1

  # Per zone too
  autoscaling {
    min_node_count  = 1
    max_node_count  = var.max_nodes_per_zone
    location_policy = "BALANCED"
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  upgrade_settings {
    max_surge       = 1
    max_unavailable = 0
  }

  node_config {
    machine_type    = var.machine_type
    disk_size_gb    = 50
    disk_type       = "pd-balanced"
    service_account = google_service_account.gke_nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    tags            = ["${var.cluster_name}-nodes"]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }
  }

  # Nodes pull images as soon as they start
  depends_on = [google_project_iam_member.node_artifact_reader]
}
