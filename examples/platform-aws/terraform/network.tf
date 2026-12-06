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
