output "rule_arn" {
  value = aws_cloudwatch_event_rule.sso_create_assignment.arn
}

output "state_machine_arn" {
  value = aws_sfn_state_machine.provisioning.arn
}
