variable "project_name" {
  type = string
}

variable "identity_store_id" {
  type = string
}

variable "sso_instance_arn" {
  type = string
}

variable "lambda_role_arn" {
  type = string
}

variable "dynamodb_table_name" {
  type = string
}

variable "rds_instances" {
  type = map(object({
    host             = string
    port             = number
    engine           = string
    admin_secret_arn = string
  }))
  default = {}
}

variable "vpc_subnet_ids" {
  type = list(string)
}

variable "vpc_security_group_ids" {
  type = list(string)
}

variable "tags" {
  type    = map(string)
  default = {}
}
