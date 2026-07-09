output "dynamodb_table_name" {
  description = "DynamoDB mapping table name"
  value       = module.dynamodb.table_name
}

output "provisioner_function_arn" {
  description = "Lambda provisioner function ARN"
  value       = module.lambda.provisioner_function_arn
}

output "drift_detector_function_arn" {
  description = "Lambda drift detector function ARN"
  value       = module.lambda.drift_detector_function_arn
}

output "eventbridge_rule_arn" {
  description = "EventBridge rule ARN"
  value       = module.eventbridge.rule_arn
}

output "state_machine_arn" {
  description = "Step Functions state machine ARN"
  value       = module.eventbridge.state_machine_arn
}
