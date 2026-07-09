terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
}

module "rica" {
  source = "github.com/AWSalchemy/rds-identity-center-automation"

  identity_store_id = "d-xxxxxxxxxx"
  sso_instance_arn  = "arn:aws:sso:::instance/ssoins-xxxxxxxxxxxxxxxx"

  rds_instances = {
    "app-db" = {
      host             = "app-db.cluster-xxx.eu-central-1.rds.amazonaws.com"
      port             = 5432
      engine           = "postgres"
      admin_secret_arn = "arn:aws:secretsmanager:eu-central-1:111111111111:secret:app-db-admin-xxxxx"
    }
  }

  permission_set_mappings = {
    "arn:aws:sso:::permissionSet/ssoins-xxx/ps-developers" = {
      db_role    = "app_readwrite"
      db_targets = ["app-db"]
    }
    "arn:aws:sso:::permissionSet/ssoins-xxx/ps-analysts" = {
      db_role    = "readonly"
      db_targets = ["app-db"]
    }
  }

  lambda_vpc_subnet_ids         = ["subnet-aaa", "subnet-bbb"]
  lambda_vpc_security_group_ids = ["sg-xxx"]

  tags = {
    Project     = "rica"
    Environment = "production"
    ManagedBy   = "terraform"
  }
}

output "provisioner_arn" {
  value = module.rica.provisioner_function_arn
}
