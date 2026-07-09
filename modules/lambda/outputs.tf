output "provisioner_function_arn" {
  value = aws_lambda_function.provisioner.arn
}

output "provisioner_function_name" {
  value = aws_lambda_function.provisioner.function_name
}

output "drift_detector_function_arn" {
  value = aws_lambda_function.drift_detector.arn
}
