# Created by the kms/ root, only looked up here
data "google_kms_crypto_key" "gke_secrets_key" {
  name     = "${var.cluster_name}-secrets-key"
  key_ring = "projects/${local.project_id}/locations/${var.region}/keyRings/${var.cluster_name}-keyring"
}

resource "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.location

  network    = google_compute_network.vpc.id
  subnetwork = google_compute_subnetwork.gke_subnet.id

  # GKE won't create a cluster without nodes, so it gets a one-node default pool that Terraform deletes.
  # Nodes come only from google_container_node_pool.workers.
  remove_default_node_pool = true
  initial_node_count       = 1
  deletion_protection      = var.deletion_protection

  datapath_provider = "ADVANCED_DATAPATH" # Dataplane V2

  release_channel {
    channel = var.env == "prod" ? "STABLE" : "REGULAR"
  }

  # Upgrades start only inside this window. GKE needs at least 48 hours of it every 32 days.
  maintenance_policy {
    recurring_window {
      start_time = "2026-01-03T02:00:00Z"
      end_time   = "2026-01-03T08:00:00Z"
      # prod on quiet weekends, dev on weekdays, when people are around to notice breakage
      recurrence = var.env == "prod" ? "FREQ=WEEKLY;BYDAY=SA,SU" : "FREQ=WEEKLY;BYDAY=TU,WE"
    }
  }

  ip_allocation_policy {
    cluster_secondary_range_name  = "k8s-pods"
    services_secondary_range_name = "k8s-services"
  }
  default_max_pods_per_node = 64 # a /25 of Pod IPs per node

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = true
  }

  # kubectl goes through the DNS endpoint, and Google checks your IAM login on every request
  control_plane_endpoints_config {
    dns_endpoint_config {
      allow_external_traffic = true
    }
  }

  # The IP endpoint is private, only the nodes reach it
  master_authorized_networks_config {
    gcp_public_cidrs_access_enabled = false # nor any Google Cloud IP, should the endpoint ever go public
  }

  workload_identity_config {
    workload_pool = "${local.project_id}.svc.id.goog"
  }

  database_encryption {
    state    = "ENCRYPTED"
    key_name = data.google_kms_crypto_key.gke_secrets_key.id
  }

  gateway_api_config {
    channel = "CHANNEL_STANDARD"
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  # No enable_components: listing them turns off the metrics GKE adds by default, like kube-state-metrics
  monitoring_config {
    managed_prometheus {
      enabled = true
    }
  }

  depends_on = [
    google_project_service.apis,
    google_project_iam_member.node_default_role,
  ]
}

# The control plane reaches private nodes only on 443 and 10250 by default.
# The OpenBao injector (8080) and Kyverno (9443) serve their webhooks elsewhere.
resource "google_compute_firewall" "control_plane_webhooks" {
  name          = "${var.cluster_name}-control-plane-webhooks"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = [var.nodes_cidr] # the control plane has its address there
  target_tags   = ["${var.cluster_name}-nodes"]

  allow {
    protocol = "tcp"
    ports    = ["8080", "9443"]
  }
}

# GCP's default SSL policy still accepts TLS 1.0. The Gateway from Q2 uses this one instead.
# floci-gcp answers 501 for SSL policies.
resource "google_compute_ssl_policy" "tls12" {
  count = var.emulator ? 0 : 1

  name            = "${var.cluster_name}-tls12"
  profile         = "MODERN"
  min_tls_version = "TLS_1_2"
  depends_on      = [google_project_service.apis]
}

output "location" {
  value = google_container_cluster.primary.location
}
