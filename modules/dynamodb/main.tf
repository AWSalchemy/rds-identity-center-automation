resource "aws_dynamodb_table" "mapping" {
  name         = "${var.project_name}-permission-set-mapping"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "permission_set_arn"

  attribute {
    name = "permission_set_arn"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = var.tags
}
