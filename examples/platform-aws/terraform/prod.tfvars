cluster_name = "platform-prod"
vpc_cidr     = "10.20.0.0/19"

# a node and a NAT gateway in each of two zones: one zone can go down
zones              = ["a", "b"]
instance_type      = "t3.large"
max_nodes_per_zone = 2
log_retention_days = 90
