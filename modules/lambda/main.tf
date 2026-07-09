data "archive_file" "provisioner" {
  type        = "zip"
  source_dir  = "${path.module}/../../sources/lambda/provisioner"
  output_path = "${path.module}/../../.build/provisioner.zip"
}

data "archive_file" "drift_detector" {
  type        = "zip"
  source_dir  = "${path.module}/../../sources/lambda/drift_detector"
  output_path = "${path.module}/../../.build/drift_detector.zip"
}

resource "aws_lambda_function" "provisioner" {
  function_name    = "${var.project_name}-provisioner"
  role             = var.lambda_role_arn
  handler          = "handler.lambda_handler"
  runtime          = "python3.12"
  timeout          = 60
  memory_size      = 256
  filename         = data.archive_file.provisioner.output_path
  source_code_hash = data.archive_file.provisioner.output_base64sha256

  environment {
    variables = {
      IDENTITY_STORE_ID  = var.identity_store_id
      SSO_INSTANCE_ARN   = var.sso_instance_arn
      MAPPING_TABLE_NAME = var.dynamodb_table_name
      RDS_INSTANCES      = jsonencode(var.rds_instances)
    }
  }

  vpc_config {
    subnet_ids         = var.vpc_subnet_ids
    security_group_ids = var.vpc_security_group_ids
  }

  layers = [aws_lambda_layer_version.db_drivers.arn]
  tags   = var.tags
}

resource "aws_lambda_function" "drift_detector" {
  function_name    = "${var.project_name}-drift-detector"
  role             = var.lambda_role_arn
  handler          = "handler.lambda_handler"
  runtime          = "python3.12"
  timeout          = 300
  memory_size      = 256
  filename         = data.archive_file.drift_detector.output_path
  source_code_hash = data.archive_file.drift_detector.output_base64sha256

  environment {
    variables = {
      IDENTITY_STORE_ID  = var.identity_store_id
      MAPPING_TABLE_NAME = var.dynamodb_table_name
      RDS_INSTANCES      = jsonencode(var.rds_instances)
    }
  }

  vpc_config {
    subnet_ids         = var.vpc_subnet_ids
    security_group_ids = var.vpc_security_group_ids
  }

  layers = [aws_lambda_layer_version.db_drivers.arn]
  tags   = var.tags
}

resource "aws_lambda_layer_version" "db_drivers" {
  layer_name          = "${var.project_name}-db-drivers"
  filename            = "${path.module}/../../sources/lambda/layers/db_drivers.zip"
  compatible_runtimes = ["python3.12"]
}
