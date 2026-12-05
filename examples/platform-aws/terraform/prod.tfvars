cluster_name = "platform-prod"
vpc_cidr     = "10.1.0.0/16"

# a node and a NAT gateway in each of two zones: one zone can go down
zones              = ["a", "b"]
instance_type      = "t3.large"
max_nodes_per_zone = 2
