variable "project_name" {
  type = string
}

variable "management_account_id" {
  description = "Management account ID where Identity Center lives"
  type        = string
}

variable "state_machine_arn" {
  description = "Step Functions state machine ARN in workload account"
  type        = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
