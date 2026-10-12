variable "region" {
  type    = string
  default = "us-east-1"
}

variable "project" {
  description = "Name prefix. IAM roles and the permissions boundary rely on the vaultwarden-* pattern."
  type        = string
  default     = "vaultwarden"
}

variable "state_bucket" {
  description = "Terraform state bucket from the bootstrap layer"
  type        = string
}

variable "vpc_cidr" {
  type    = string
  default = "10.40.0.0/16"
}

variable "az_count" {
  description = "Number of AZs. RDS subnet groups need at least 2."
  type        = number
  default     = 2
}

variable "container_port" {
  description = "Port Vaultwarden listens on. Set ROCKET_PORT to this value in the task definition."
  type        = number
  default     = 8080
}

variable "db_engine_version" {
  type    = string
  default = "16"
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "GiB"
  type        = number
  default     = 20
}

variable "restore_snapshot_id" {
  description = "Set to a final snapshot ID to restore vault data from the last session. Leave null for an empty database."
  type        = string
  default     = null
}
