variable "project_name" {
  type = string
}

variable "region" {
  type = string
}

variable "identity_store_id" {
  type = string
}

variable "workload_account_ids" {
  description = "Set of workload account IDs to forward events to"
  type        = set(string)
}

variable "tags" {
  type    = map(string)
  default = {}
}
