env = "dev"

# one control plane and one node, in one zone
location           = "europe-west3-a"
node_zones         = ["europe-west3-a"]
machine_type       = "e2-standard-4"
max_nodes_per_zone = 1

nodes_cidr         = "10.0.0.0/20"
pods_cidr          = "10.16.0.0/14"
services_cidr      = "10.20.0.0/20"
control_plane_cidr = "172.16.0.0/28"
