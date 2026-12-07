resource "google_project_service" "apis" {
  for_each = toset([
    "compute.googleapis.com",
    "container.googleapis.com",
    "iam.googleapis.com",
    "artifactregistry.googleapis.com",
  ])

  service            = each.key
  disable_on_destroy = false
}

resource "google_compute_network" "vpc" {
  name                    = "${var.cluster_name}-vpc"
  routing_mode            = "REGIONAL"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.apis]
}

resource "google_compute_subnetwork" "gke_subnet" {
  name                     = "${var.cluster_name}-private-subnet"
  ip_cidr_range            = var.nodes_cidr
  region                   = var.region
  network                  = google_compute_network.vpc.id
  private_ip_google_access = true # Artifact Registry and Google APIs without NAT

  secondary_ip_range {
    range_name    = "k8s-pods"
    ip_cidr_range = var.pods_cidr # a /25 per node, a /20 has room for 32 nodes
  }

  secondary_ip_range {
    range_name    = "k8s-services"
    ip_cidr_range = var.services_cidr
  }

  # Flow logs: a sample of the connections to and from every VM, for when something looks wrong
  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.1 # billed per GB, raise it while you investigate
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# Outbound internet for private nodes. floci-gcp answers 501 for both.
resource "google_compute_router" "router" {
  count = var.emulator ? 0 : 1

  name    = "${var.cluster_name}-router"
  region  = var.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  count = var.emulator ? 0 : 1

  name                               = "${var.cluster_name}-nat"
  router                             = google_compute_router.router[0].name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  # A node gets more ports when it's busy, instead of a fixed 64
  enable_dynamic_port_allocation      = true
  enable_endpoint_independent_mapping = false # must be off with dynamic port allocation
  min_ports_per_vm                    = 64
  max_ports_per_vm                    = 4096

  # Only the connections NAT had to drop, like when a node ran out of ports
  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# GCP already drops what no rule allows, but that implied rule logs nothing. This one does.
resource "google_compute_firewall" "deny_all_ingress" {
  name          = "${var.cluster_name}-deny-all-ingress"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  priority      = 65534
  source_ranges = ["0.0.0.0/0"]

  deny {
    protocol = "all"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}
