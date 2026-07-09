# Cross-Account Setup
#
# Deploy in TWO steps:
#   1. Workload account (where RDS lives) — RICA + receiver
#   2. Management account (where Identity Center lives) — sender/enricher
#
# The enricher Lambda resolves usernames in the management account
# before forwarding events, so workload account needs no cross-account
# access to Identity Store.

# ============================================================
# STEP 1: Workload Account
# ============================================================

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
      admin_secret_arn = "arn:aws:secretsmanager:eu-central-1:222222222222:secret:app-db-admin"
    }
  }

  permission_set_mappings = {
    "arn:aws:sso:::permissionSet/ssoins-xxx/ps-developers" = {
      db_role    = "read_write"
      db_targets = ["app-db"]
    }
  }

  lambda_vpc_subnet_ids         = ["subnet-aaa", "subnet-bbb"]
  lambda_vpc_security_group_ids = ["sg-xxx"]
}

module "rica_receiver" {
  source = "github.com/AWSalchemy/rds-identity-center-automation//modules/cross-account-receiver"

  project_name          = "rica"
  management_account_id = "111111111111"
  state_machine_arn     = module.rica.state_machine_arn
}

# ============================================================
# STEP 2: Management Account (separate Terraform workspace)
# ============================================================
#
# module "rica_sender" {
#   source = "github.com/AWSalchemy/rds-identity-center-automation//modules/cross-account-sender"
#
#   project_name         = "rica"
#   region               = "eu-central-1"
#   identity_store_id    = "d-xxxxxxxxxx"
#   workload_account_ids = ["222222222222"]
# }
