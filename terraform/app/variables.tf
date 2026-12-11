variable "instance_type" {
  description = "EC2 type of the server. Chosen from the RAM measured in PLAN_DEPLOY_AWS.md step 0.1 (no default on purpose)."
  type        = string
}

variable "root_volume_gb" {
  description = "Disk of the server: Docker images (the AI image is large), models, logs."
  type        = number
  default     = 60
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "db_allocated_storage_gb" {
  type    = number
  default = 20
}

variable "db_max_allocated_storage_gb" {
  description = "Upper bound for RDS storage autoscaling."
  type        = number
  default     = 50
}

variable "db_restore_snapshot" {
  description = "Name of an RDS snapshot to rebuild the database from (after \"terraform destroy\"). null = new empty database."
  type        = string
  default     = null
}

variable "db_password_version" {
  description = "Increase by 1 after changing DB_PASSWORD in Parameter Store, so Terraform sends the new password to RDS."
  type        = number
  default     = 1
}

variable "git_branch" {
  description = "Branch the server deploys."
  type        = string
  default     = "main"
}

variable "infra_repo" {
  description = "GitHub repository of this folder, as owner/name."
  type        = string
  default     = "Captonse2-Voice-Phishing/IVPDS-Infrastructure"
}

variable "backend_repo" {
  description = "GitHub repository of the backend and AI service, as owner/name."
  type        = string
  default     = "Captonse2-Voice-Phishing/ivpds-backend"
}
