variable "project_name" {
  type = string
}

variable "rds_instances" {
  type = map(object({
    host             = string
    port             = number
    engine           = string
    admin_secret_arn = string
  }))
}

variable "dynamodb_table_arn" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
