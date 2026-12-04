resource "aws_vpc" "vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true # the private API endpoint resolves through the VPC's DNS

  tags = { Name = "${var.cluster_name}-vpc" }
}

# EKS wants subnets in at least two zones.
# Pods get their IPs from here too, so the private ranges are large.
resource "aws_subnet" "private" {
  for_each = {
    a = "10.0.0.0/18"
    b = "10.0.64.0/18"
  }

  vpc_id            = aws_vpc.vpc.id
  availability_zone = "${var.region}${each.key}"
  cidr_block        = each.value

  tags = {
    Name                              = "${var.cluster_name}-private-${each.key}"
    "kubernetes.io/role/internal-elb" = "1"
  }
}

# Only the NAT gateway and public load balancers live here, never a node
resource "aws_subnet" "public" {
  for_each = {
    a = "10.0.128.0/24"
    b = "10.0.129.0/24"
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

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = { Name = "${var.cluster_name}-nat" }
}

# Outbound internet for private nodes. One for both zones; a cluster you keep gets one per zone.
resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public["a"].id

  tags = { Name = "${var.cluster_name}-nat" }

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

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.vpc.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }

  tags = { Name = "${var.cluster_name}-private" }
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private" {
  for_each = aws_subnet.private

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}

# ECR keeps image layers in S3. This route is free and keeps them off the NAT gateway.
resource "aws_vpc_endpoint" "s3" {
  vpc_id          = aws_vpc.vpc.id
  service_name    = "com.amazonaws.${var.region}.s3"
  route_table_ids = [aws_route_table.private.id]

  tags = { Name = "${var.cluster_name}-s3" }
}
