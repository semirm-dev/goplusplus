cluster_name = "platform-dev"
vpc_cidr     = "10.10.0.0/19"

# one node and one NAT gateway, in one zone
zones              = ["a"]
instance_type      = "t3.xlarge"
max_nodes_per_zone = 1
log_retention_days = 30
