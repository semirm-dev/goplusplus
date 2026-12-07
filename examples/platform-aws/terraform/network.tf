resource "aws_vpc" "vpc" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true # the private API endpoint resolves through the VPC's DNS

  tags = { Name = "${var.cluster_name}-vpc" }
}

# EKS wants subnets in at least two zones, also for a cluster with nodes in one.
# Pods get their IPs from here too, so the private ranges are large.
resource "aws_subnet" "private" {
  for_each = {
    a = cidrsubnet(var.vpc_cidr, 2, 0) # 10.10.0.0/21 in dev
    b = cidrsubnet(var.vpc_cidr, 2, 1) # 10.10.8.0/21
  }

  vpc_id            = aws_vpc.vpc.id
  availability_zone = "${var.region}${each.key}"
  cidr_block        = each.value

  tags = {
    Name                              = "${var.cluster_name}-private-${each.key}"
    "kubernetes.io/role/internal-elb" = "1"
  }
}

# Where the EKS control plane puts its network interfaces. Pods take their IPs from the private
# subnets, so on their own they could use up the IPs a cluster upgrade needs.
resource "aws_subnet" "control_plane" {
  for_each = {
    a = cidrsubnet(var.vpc_cidr, 8, 200) # 10.10.25.0/27 in dev
    b = cidrsubnet(var.vpc_cidr, 8, 201) # 10.10.25.32/27
  }

  vpc_id            = aws_vpc.vpc.id
  availability_zone = "${var.region}${each.key}"
  cidr_block        = each.value

  tags = { Name = "${var.cluster_name}-control-plane-${each.key}" }
}

# Only NAT gateways and public load balancers live here, never a node
resource "aws_subnet" "public" {
  for_each = {
    a = cidrsubnet(var.vpc_cidr, 6, 48) # 10.10.24.0/25 in dev
    b = cidrsubnet(var.vpc_cidr, 6, 49) # 10.10.24.128/25
  }

  vpc_id            = aws_vpc.vpc.id
  availability_zone = "${var.region}${each.key}"
  cidr_block        = each.value

  tags = {
    Name                     = "${var.cluster_name}-public-${each.key}"
    "kubernetes.io/role/elb" = "1"
  }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.vpc.id

  tags = { Name = "${var.cluster_name}-igw" }
}

# Outbound internet for private nodes, one NAT gateway in every zone that has nodes
resource "aws_eip" "nat" {
  for_each = toset(var.zones)

  domain = "vpc"

  tags = { Name = "${var.cluster_name}-nat-${each.key}" }
}

resource "aws_nat_gateway" "nat" {
  for_each = toset(var.zones)

  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public[each.key].id

  tags = { Name = "${var.cluster_name}-nat-${each.key}" }

  depends_on = [aws_internet_gateway.igw]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = { Name = "${var.cluster_name}-public" }
}

# Each private subnet uses the NAT gateway in its own zone, or the only one there is
resource "aws_route_table" "private" {
  for_each = aws_subnet.private

  vpc_id = aws_vpc.vpc.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = try(aws_nat_gateway.nat[each.key], aws_nat_gateway.nat[var.zones[0]]).id
  }

  tags = { Name = "${var.cluster_name}-private-${each.key}" }
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private" {
  for_each = aws_subnet.private

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private[each.key].id
}

# ECR keeps image layers in S3. This route is free and keeps them off the NAT gateway.
resource "aws_vpc_endpoint" "s3" {
  vpc_id          = aws_vpc.vpc.id
  service_name    = "com.amazonaws.${var.region}.s3"
  route_table_ids = [for table in aws_route_table.private : table.id]

  tags = { Name = "${var.cluster_name}-s3" }
}

# The default security group lets its members talk to each other. Emptied, so whatever
# lands in it by accident can't talk to anything.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.vpc.id
}

# Flow logs: who talked to whom, for when something looks wrong. S3 costs far less than CloudWatch for this.
resource "aws_s3_bucket" "flow_logs" {
  bucket_prefix = "${var.cluster_name}-flow-logs-"
  force_destroy = !var.deletion_protection # true only when eks-down.sh tears the cluster down
}

resource "aws_s3_bucket_public_access_block" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id

  rule {
    id     = "expire"
    status = "Enabled"

    filter {}

    expiration {
      days = var.log_retention_days
    }
  }
}

# Only the flow logs service may write, and only for this account
resource "aws_s3_bucket_policy" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.flow_logs.arn}/*"
        Principal = { Service = "delivery.logs.amazonaws.com" }
        Condition = { StringEquals = { "aws:SourceAccount" = aws_vpc.vpc.owner_id } }
      },
      {
        Effect    = "Allow"
        Action    = ["s3:GetBucketAcl", "s3:ListBucket"]
        Resource  = aws_s3_bucket.flow_logs.arn
        Principal = { Service = "delivery.logs.amazonaws.com" }
        Condition = { StringEquals = { "aws:SourceAccount" = aws_vpc.vpc.owner_id } }
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.flow_logs]
}

resource "aws_flow_log" "vpc" {
  vpc_id                   = aws_vpc.vpc.id
  traffic_type             = "ALL"
  log_destination_type     = "s3"
  log_destination          = aws_s3_bucket.flow_logs.arn
  max_aggregation_interval = 600

  tags = { Name = "${var.cluster_name}-vpc" }

  depends_on = [aws_s3_bucket_policy.flow_logs]
}
