# Default VPC of the region: enough for one server and one database. Both security groups live here (base) so the
# app stack can be destroyed and rebuilt without touching them.

data "aws_vpc" "default" {
  default = true
}

resource "aws_security_group" "web" {
  name        = "ivpds-web-sg"
  description = "IVPDS server: HTTP and HTTPS from anywhere (Caddy). No SSH: Session Manager only."
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "web" {
  for_each = {
    http_v4  = { port = 80, cidr_ipv4 = "0.0.0.0/0", cidr_ipv6 = null }
    https_v4 = { port = 443, cidr_ipv4 = "0.0.0.0/0", cidr_ipv6 = null }
    http_v6  = { port = 80, cidr_ipv4 = null, cidr_ipv6 = "::/0" }
    https_v6 = { port = 443, cidr_ipv4 = null, cidr_ipv6 = "::/0" }
  }
  security_group_id = aws_security_group.web.id
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = each.value.cidr_ipv4
  cidr_ipv6         = each.value.cidr_ipv6
}

# HTTP/3 (QUIC) to Caddy.
resource "aws_vpc_security_group_ingress_rule" "web_quic" {
  security_group_id = aws_security_group.web.id
  ip_protocol       = "udp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "web_all" {
  security_group_id = aws_security_group.web.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_security_group" "db" {
  name        = "ivpds-db-sg"
  description = "IVPDS database: PostgreSQL from the IVPDS server only."
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "db_from_web" {
  security_group_id            = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.web.id
}

# Elastic IP of the server. Kept in base so destroying and rebuilding the app stack keeps the same address, and the
# "api" A record at Nhân Hòa never has to change.
resource "aws_eip" "api" {
  domain = "vpc"
  tags   = { Name = "ivpds-ip" }
}
