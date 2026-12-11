# The one server: Caddy + backend + AI service in Docker Compose. No key pair and no SSH port: open a shell with
# Session Manager (EC2 console -> Connect). user_data installs Docker and clones this repository; the application is
# started by scripts/bootstrap-server.sh (PLAN_DEPLOY_AWS.md step 1.7).

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

resource "aws_instance" "app" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = data.aws_subnets.default.ids[0]
  vpc_security_group_ids = [local.base.web_security_group_id]
  iam_instance_profile   = local.base.ec2_instance_profile

  # IMDSv2 only.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_gb
    encrypted             = true
    delete_on_termination = true
  }

  user_data = templatefile("${path.module}/user_data.sh", {
    region        = local.base.region
    ssm_prefix    = local.base.ssm_prefix
    models_bucket = local.base.buckets["models"]
    audio_bucket  = local.base.buckets["audio"]
    api_domain    = local.base.api_domain
    git_branch    = var.git_branch
    infra_repo    = var.infra_repo
    backend_repo  = var.backend_repo
  })

  tags = { Name = "ivpds-app" }

  lifecycle {
    # A newer Ubuntu image or an edited user_data must not replace a running server; rebuild deliberately instead.
    ignore_changes = [ami, user_data]
  }
}

resource "aws_eip_association" "app" {
  instance_id   = aws_instance.app.id
  allocation_id = local.base.elastic_ip_allocation_id
}
