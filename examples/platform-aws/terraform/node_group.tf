resource "aws_launch_template" "workers" {
  name = "${var.cluster_name}-workers"

  # One hop: the node reaches its own role's credentials, a pod behind it doesn't
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # The default is 35 pods on a t3.large, too few for this platform
  user_data = base64encode(<<-EOT
    MIME-Version: 1.0
    Content-Type: multipart/mixed; boundary="BOUNDARY"

    --BOUNDARY
    Content-Type: application/node.eks.aws

    apiVersion: node.eks.aws/v1alpha1
    kind: NodeConfig
    spec:
      kubelet:
        config:
          maxPods: 110

    --BOUNDARY--
  EOT
  )

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size = 50
      volume_type = "gp3"
      encrypted   = true
    }
  }
}

# One group per zone: a disk stays in its zone, so the autoscaler must be able to add a node there
resource "aws_eks_node_group" "workers" {
  for_each = toset(var.zones)

  cluster_name    = aws_eks_cluster.primary.name
  node_group_name = "${var.cluster_name}-workers-${each.key}"
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = [aws_subnet.private[each.key].id]
  instance_types  = [var.instance_type]

  launch_template {
    id      = aws_launch_template.workers.id
    version = aws_launch_template.workers.latest_version
  }

  scaling_config {
    min_size     = 1
    desired_size = 1
    max_size     = var.max_nodes_per_zone
  }

  update_config {
    max_unavailable = 1
  }

  # EKS replaces a node that stays NotReady, like GKE's auto_repair
  node_repair_config {
    enabled = true
  }

  # The autoscaler owns desired_size after the first apply
  lifecycle {
    ignore_changes = [scaling_config[0].desired_size]
  }

  # Without its policies or a way out through NAT, a node never joins
  depends_on = [
    aws_iam_role_policy_attachment.node,
    aws_route_table_association.private,
  ]
}
