module "dynamodb" {
  source = "./modules/dynamodb"

  project_name = var.project_name
  tags         = var.tags
}

module "iam" {
  source = "./modules/iam"

  project_name       = var.project_name
  rds_instances      = var.rds_instances
  dynamodb_table_arn = module.dynamodb.table_arn
  tags               = var.tags
}

module "lambda" {
  source = "./modules/lambda"

  project_name           = var.project_name
  identity_store_id      = var.identity_store_id
  sso_instance_arn       = var.sso_instance_arn
  lambda_role_arn        = module.iam.lambda_role_arn
  dynamodb_table_name    = module.dynamodb.table_name
  rds_instances          = var.rds_instances
  vpc_subnet_ids         = var.lambda_vpc_subnet_ids
  vpc_security_group_ids = var.lambda_vpc_security_group_ids
  tags                   = var.tags
}

module "eventbridge" {
  source = "./modules/eventbridge"

  project_name                = var.project_name
  sso_instance_arn            = var.sso_instance_arn
  provisioner_function_arn    = module.lambda.provisioner_function_arn
  drift_detector_function_arn = module.lambda.drift_detector_function_arn
  drift_detection_schedule    = var.drift_detection_schedule
  tags                        = var.tags
}

# Seed DynamoDB mapping table
resource "aws_dynamodb_table_item" "permission_set_mappings" {
  for_each   = var.permission_set_mappings
  table_name = module.dynamodb.table_name
  hash_key   = "permission_set_arn"

  item = jsonencode({
    permission_set_arn = { S = each.key }
    db_role            = { S = each.value.db_role }
    db_targets         = { L = [for t in each.value.db_targets : { S = t }] }
  })
}
