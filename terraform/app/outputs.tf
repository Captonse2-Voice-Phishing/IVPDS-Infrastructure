output "instance_id" {
  description = "EC2 -> Instances -> this id -> Connect -> Session Manager."
  value       = aws_instance.app.id
}

output "public_ip" {
  description = "Must equal the A record \"api\" at Nhân Hòa (it is the Elastic IP of the base stack)."
  value       = aws_eip_association.app.public_ip
}

output "db_endpoint" {
  value = aws_db_instance.this.address
}

output "db_final_snapshot_on_destroy" {
  description = "Name of the snapshot \"terraform destroy\" will leave; pass it as db_restore_snapshot to rebuild."
  value       = aws_db_instance.this.final_snapshot_identifier
}
