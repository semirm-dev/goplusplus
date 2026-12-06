env = "prod"

# a control plane in three zones and a node in two of them: one zone can go down
location           = "europe-west3"
node_zones         = ["europe-west3-a", "europe-west3-b"]
machine_type       = "e2-standard-2"
max_nodes_per_zone = 2

nodes_cidr    = "10.20.0.0/25"
pods_cidr     = "10.20.16.0/20"
services_cidr = "10.20.4.0/23"
