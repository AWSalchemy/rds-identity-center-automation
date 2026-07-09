resource "aws_cloudwatch_event_rule" "sso_create_assignment" {
  name        = "${var.project_name}-sso-create-assignment"
  description = "Captures Identity Center CreateAccountAssignment events"

  event_pattern = jsonencode({
    source      = ["aws.sso"]
    detail-type = ["AWS API Call via CloudTrail"]
    detail = {
      eventSource = ["sso.amazonaws.com"]
      eventName   = ["CreateAccountAssignment"]
    }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_rule" "sso_delete_assignment" {
  name        = "${var.project_name}-sso-delete-assignment"
  description = "Captures Identity Center DeleteAccountAssignment events"

  event_pattern = jsonencode({
    source      = ["aws.sso"]
    detail-type = ["AWS API Call via CloudTrail"]
    detail = {
      eventSource = ["sso.amazonaws.com"]
      eventName   = ["DeleteAccountAssignment"]
    }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_rule" "drift_detection" {
  name                = "${var.project_name}-drift-detection"
  description         = "Periodic drift detection schedule"
  schedule_expression = var.drift_detection_schedule

  tags = var.tags
}

# Step Functions state machine
resource "aws_sfn_state_machine" "provisioning" {
  name     = "${var.project_name}-provisioning-workflow"
  role_arn = aws_iam_role.step_functions.arn

  definition = jsonencode({
    Comment = "RDS IAM User Provisioning Workflow"
    StartAt = "DetermineAction"
    States = {
      DetermineAction = {
        Type = "Choice"
        Choices = [
          {
            Variable     = "$.detail.eventName"
            StringEquals = "CreateAccountAssignment"
            Next         = "ProvisionUser"
          },
          {
            Variable     = "$.detail.eventName"
            StringEquals = "DeleteAccountAssignment"
            Next         = "DeprovisionUser"
          }
        ]
        Default = "ProvisionUser"
      }
      ProvisionUser = {
        Type     = "Task"
        Resource = "arn:aws:states:::lambda:invoke"
        Parameters = {
          FunctionName = var.provisioner_function_arn
          Payload = {
            "action"  = "provision"
            "event.$" = "$"
          }
        }
        End = true
      }
      DeprovisionUser = {
        Type     = "Task"
        Resource = "arn:aws:states:::lambda:invoke"
        Parameters = {
          FunctionName = var.provisioner_function_arn
          Payload = {
            "action"  = "deprovision"
            "event.$" = "$"
          }
        }
        End = true
      }
    }
  })

  tags = var.tags
}

# EventBridge targets
resource "aws_cloudwatch_event_target" "create_to_sfn" {
  rule     = aws_cloudwatch_event_rule.sso_create_assignment.name
  arn      = aws_sfn_state_machine.provisioning.arn
  role_arn = aws_iam_role.eventbridge.arn
}

resource "aws_cloudwatch_event_target" "delete_to_sfn" {
  rule     = aws_cloudwatch_event_rule.sso_delete_assignment.name
  arn      = aws_sfn_state_machine.provisioning.arn
  role_arn = aws_iam_role.eventbridge.arn
}

resource "aws_cloudwatch_event_target" "drift_to_lambda" {
  rule = aws_cloudwatch_event_rule.drift_detection.name
  arn  = var.drift_detector_function_arn
}

resource "aws_lambda_permission" "drift_detector" {
  statement_id  = "AllowEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = var.drift_detector_function_arn
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.drift_detection.arn
}

# IAM for Step Functions
resource "aws_iam_role" "step_functions" {
  name = "${var.project_name}-sfn-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "states.amazonaws.com" }
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "step_functions" {
  name = "${var.project_name}-sfn-policy"
  role = aws_iam_role.step_functions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["lambda:InvokeFunction"]
      Resource = [var.provisioner_function_arn]
    }]
  })
}

# IAM for EventBridge
resource "aws_iam_role" "eventbridge" {
  name = "${var.project_name}-eventbridge-role"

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

resource "aws_iam_role_policy" "eventbridge" {
  name = "${var.project_name}-eventbridge-policy"
  role = aws_iam_role.eventbridge.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["states:StartExecution"]
      Resource = [aws_sfn_state_machine.provisioning.arn]
    }]
  })
}
