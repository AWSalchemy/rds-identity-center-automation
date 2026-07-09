output "enricher_function_arn" {
  value = aws_lambda_function.enricher.arn
}

output "forwarder_rule_arn" {
  value = aws_cloudwatch_event_rule.sso_forward.arn
}
