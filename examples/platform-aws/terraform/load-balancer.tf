# The controller that creates the load balancer in front of the Gateway
resource "aws_iam_role" "load_balancer" {
  name               = "${var.cluster_name}-load-balancer-controller"
  assume_role_policy = data.aws_iam_policy_document.pod_identity.json
}

# The project's own policy, downloaded for the version we run
resource "aws_iam_role_policy" "load_balancer" {
  name   = "load-balancer-controller"
  role   = aws_iam_role.load_balancer.name
  policy = file("${path.module}/load-balancer-policy.json")
}

resource "aws_eks_pod_identity_association" "load_balancer" {
  cluster_name    = aws_eks_cluster.primary.name
  namespace       = "kube-system"
  service_account = "aws-load-balancer-controller"
  role_arn        = aws_iam_role.load_balancer.arn
}
