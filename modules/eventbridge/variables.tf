variable "project_name" {
  type = string
}

variable "sso_instance_arn" {
  type = string
}

variable "provisioner_function_arn" {
  type = string
}

variable "drift_detector_function_arn" {
  type = string
}

variable "drift_detection_schedule" {
  type    = string
  default = "rate(6 hours)"
}

variable "tags" {
  type    = map(string)
  default = {}
}
