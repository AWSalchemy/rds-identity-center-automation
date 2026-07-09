variable "project_name" {
  description = "Project name prefix for all resources"
  type        = string
  default     = "rica"
}

variable "identity_store_id" {
  description = "AWS Identity Store ID (e.g., d-1234567890)"
  type        = string
}

variable "sso_instance_arn" {
  description = "AWS SSO Instance ARN"
  type        = string
}

variable "rds_instances" {
  description = "Map of RDS instances to manage"
  type = map(object({
    host             = string
    port             = number
    engine           = string # "postgres" or "mysql"
    admin_secret_arn = string
  }))
}

variable "permission_set_mappings" {
  description = "Map of permission set ARN to DB role and target instances"
  type = map(object({
    db_role    = string
    db_targets = list(string)
  }))
}

variable "lambda_vpc_subnet_ids" {
  description = "VPC subnet IDs for Lambda (must reach RDS)"
  type        = list(string)
}

variable "lambda_vpc_security_group_ids" {
  description = "Security group IDs for Lambda"
  type        = list(string)
}

variable "drift_detection_schedule" {
  description = "CloudWatch schedule expression for drift detection"
  type        = string
  default     = "rate(6 hours)"
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
