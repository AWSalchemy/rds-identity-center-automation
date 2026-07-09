# This module deploys in the WORKLOAD account (where RDS is)
# It receives forwarded SSO events from management account

resource "aws_cloudwatch_event_bus" "receiver" {
  name = "${var.project_name}-receiver"
  tags = var.tags
}

# Allow management account to put events on this bus
resource "aws_cloudwatch_event_bus_policy" "allow_management" {
  event_bus_name = aws_cloudwatch_event_bus.receiver.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowManagementAccountPutEvents"
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${var.management_account_id}:root" }
      Action    = "events:PutEvents"
      Resource  = aws_cloudwatch_event_bus.receiver.arn
    }]
  })
}

# Rule on custom bus to trigger Step Functions (matches enriched events)
resource "aws_cloudwatch_event_rule" "sso_received" {
  name           = "${var.project_name}-sso-received"
  event_bus_name = aws_cloudwatch_event_bus.receiver.name
  description    = "Process enriched SSO assignment events from management account"

  event_pattern = jsonencode({
    source      = ["rica.enricher"]
    detail-type = ["RICA SSO Assignment"]
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "to_sfn" {
  rule           = aws_cloudwatch_event_rule.sso_received.name
  event_bus_name = aws_cloudwatch_event_bus.receiver.name
  arn            = var.state_machine_arn
  role_arn       = aws_iam_role.receiver_eventbridge.arn
}

resource "aws_iam_role" "receiver_eventbridge" {
  name = "${var.project_name}-receiver-eventbridge"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "receiver_eventbridge" {
  name = "${var.project_name}-receiver-eventbridge"
  role = aws_iam_role.receiver_eventbridge.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["states:StartExecution"]
      Resource = [var.state_machine_arn]
    }]
  })
}
