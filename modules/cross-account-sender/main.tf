# This module deploys in the MANAGEMENT account (where Identity Center is)
# It enriches SSO events with resolved usernames and forwards to workload accounts

data "archive_file" "enricher" {
  type        = "zip"
  source_dir  = "${path.module}/../../sources/lambda/enricher"
  output_path = "${path.module}/../../.build/enricher.zip"
}

# EventBridge rule catches SSO events
resource "aws_cloudwatch_event_rule" "sso_forward" {
  name        = "${var.project_name}-sso-forward"
  description = "Captures SSO assignment events for enrichment and forwarding"

  event_pattern = jsonencode({
    source      = ["aws.sso"]
    detail-type = ["AWS API Call via CloudTrail"]
    detail = {
      eventSource = ["sso.amazonaws.com"]
      eventName   = ["CreateAccountAssignment", "DeleteAccountAssignment"]
    }
  })

  tags = var.tags
}

# Target = enricher Lambda (not direct forward)
resource "aws_cloudwatch_event_target" "to_enricher" {
  rule = aws_cloudwatch_event_rule.sso_forward.name
  arn  = aws_lambda_function.enricher.arn
}

resource "aws_lambda_permission" "eventbridge_enricher" {
  statement_id  = "AllowEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.enricher.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.sso_forward.arn
}

# Enricher Lambda
resource "aws_lambda_function" "enricher" {
  function_name    = "${var.project_name}-enricher"
  role             = aws_iam_role.enricher.arn
  handler          = "handler.lambda_handler"
  runtime          = "python3.12"
  timeout          = 30
  memory_size      = 128
  filename         = data.archive_file.enricher.output_path
  source_code_hash = data.archive_file.enricher.output_base64sha256

  environment {
    variables = {
      IDENTITY_STORE_ID = var.identity_store_id
      WORKLOAD_EVENT_BUSES = jsonencode([
        for id in var.workload_account_ids :
        "arn:aws:events:${var.region}:${id}:event-bus/${var.project_name}-receiver"
      ])
    }
  }

  tags = var.tags
}

# IAM for enricher Lambda
resource "aws_iam_role" "enricher" {
  name = "${var.project_name}-enricher-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "enricher" {
  name = "${var.project_name}-enricher-policy"
  role = aws_iam_role.enricher.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "identitystore:DescribeUser",
          "identitystore:DescribeGroup",
          "identitystore:ListGroupMemberships"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = ["events:PutEvents"]
        Resource = [
          for id in var.workload_account_ids :
          "arn:aws:events:${var.region}:${id}:event-bus/${var.project_name}-receiver"
        ]
      }
    ]
  })
}
