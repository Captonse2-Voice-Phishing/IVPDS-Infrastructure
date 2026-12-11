# PostgreSQL 17 on RDS: private (no public address), reachable only from the server's security group, SSL enforced
# (rds.force_ssl is on by default for PostgreSQL 15+). Flyway in the backend creates the tables at first start.

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

resource "aws_db_subnet_group" "this" {
  name       = "ivpds-db-subnets"
  subnet_ids = data.aws_subnets.default.ids
}

# Read at apply time and passed to RDS as a write-only argument: the password is in neither the plan nor the state.
data "aws_caller_identity" "current" {}

ephemeral "aws_ssm_parameter" "db_password" {
  arn             = "arn:aws:ssm:${local.base.region}:${data.aws_caller_identity.current.account_id}:parameter${local.base.ssm_prefix}/DB_PASSWORD"
  with_decryption = true
}

# A new suffix for every database created, so each "terraform destroy" leaves a final snapshot with a unique name.
resource "random_id" "final_snapshot" {
  byte_length = 4
}

resource "aws_db_instance" "this" {
  identifier     = "ivpds-db"
  engine         = "postgres"
  engine_version = "17"
  instance_class = var.db_instance_class

  allocated_storage     = var.db_allocated_storage_gb
  max_allocated_storage = var.db_max_allocated_storage_gb
  storage_type          = "gp3"
  storage_encrypted     = true

  # Ignored by AWS when restoring from a snapshot (the snapshot already has them).
  db_name  = var.db_restore_snapshot == null ? "ivpds" : null
  username = "ivpds"

  password_wo         = ephemeral.aws_ssm_parameter.db_password.value
  password_wo_version = var.db_password_version

  snapshot_identifier = var.db_restore_snapshot

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [local.base.db_security_group_id]
  publicly_accessible    = false
  multi_az               = false

  backup_retention_period    = 7
  backup_window              = "18:00-19:00" # 01:00-02:00 in Vietnam
  maintenance_window         = "sun:19:00-sun:20:00"
  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true

  # "terraform destroy" of this stack is the normal way to stop paying when IVPDS is not in use (plan section 7.2):
  # no deletion protection, but a final snapshot is always taken first, and the database is rebuilt from it.
  deletion_protection       = false
  skip_final_snapshot       = false
  final_snapshot_identifier = "ivpds-db-final-${random_id.final_snapshot.hex}"
  delete_automated_backups  = false

  lifecycle {
    # Changing db_restore_snapshot later must not replace a running database.
    ignore_changes = [snapshot_identifier, db_name]
  }
}

# Not a secret: the server reads it with the other runtime settings (scripts/render-env.sh).
resource "aws_ssm_parameter" "db_host" {
  name  = "${local.base.ssm_prefix}/DB_HOST"
  type  = "String"
  value = aws_db_instance.this.address
}
