<p align="center">
  <img src="https://img.shields.io/badge/terraform-%3E%3D1.5-blue?logo=terraform" alt="Terraform">
  <img src="https://img.shields.io/badge/aws-Identity%20Center%20%2B%20RDS-orange?logo=amazonaws" alt="AWS">
  <img src="https://img.shields.io/badge/license-Apache%202.0-green" alt="License">
  <img src="https://img.shields.io/badge/engine-PostgreSQL%20%7C%20MySQL-blue?logo=postgresql" alt="Engines">
</p>

# RICA — RDS Identity Center Automation

Automatically provision and deprovision IAM-authenticated database users on Amazon RDS when users are assigned to AWS Identity Center (SSO) permission sets.

Think of it as [AFT (Account Factory for Terraform)](https://docs.aws.amazon.com/controltower/latest/userguide/aft-overview.html) but for RDS database access.

---

## How It Works

```
┌─────────────────────────┐       ┌──────────────┐       ┌───────────────────┐
│  Identity Center        │──────▶│  EventBridge │──────▶│  Step Functions    │
│  (Assign Permission Set)│       │              │       │                    │
└─────────────────────────┘       └──────────────┘       └────────┬───────────┘
                                                                  │
                                                                  ▼
┌─────────────────────────┐       ┌──────────────┐       ┌───────────────────┐
│  DynamoDB               │◀─────▶│   Lambda     │──────▶│  RDS              │
│  (Permission Set → Role)│       │  Provisioner │       │  (CREATE USER)    │
└─────────────────────────┘       └──────────────┘       └───────────────────┘
```

1. Admin assigns a user/group to a permission set in Identity Center
2. CloudTrail captures the event → EventBridge triggers Step Functions
3. Lambda resolves the username, creates an IAM-authenticated DB user, grants the mapped role
4. Lambda attaches `rds-db:connect` inline policy to the permission set
5. User connects to RDS using `aws rds generate-db-auth-token` — no passwords needed

**Deprovisioning** works the same way in reverse when an assignment is removed.

---

## Features

- 🔄 **Event-driven** — Real-time provisioning on Identity Center changes
- 📋 **Declarative mapping** — Permission Set → DB Role defined in DynamoDB
- 🐘 **Multi-engine** — PostgreSQL and MySQL support
- 🗑️ **Auto-deprovision** — Removes DB users when access is revoked
- 🔍 **Drift detection** — Periodic reconciliation of expected vs actual state
- 🌐 **Cross-account** — Enricher Lambda pattern for multi-account setups
- 📝 **Audit trail** — Full CloudWatch logging of all operations

---

## Quick Start

### Prerequisites

- AWS Identity Center enabled
- CloudTrail enabled
- RDS instance with IAM authentication enabled
- Terraform >= 1.5

### Usage

```hcl
module "rica" {
  source = "github.com/AWSalchemy/rds-identity-center-automation"

  identity_store_id = "d-xxxxxxxxxx"
  sso_instance_arn  = "arn:aws:sso:::instance/ssoins-xxxxxxxxxxxxxxxx"

  rds_instances = {
    "my-db" = {
      host             = "my-db.cluster-xxx.eu-central-1.rds.amazonaws.com"
      port             = 5432
      engine           = "postgres"
      admin_secret_arn = "arn:aws:secretsmanager:eu-central-1:111111111111:secret:my-db-admin"
    }
  }

  permission_set_mappings = {
    "arn:aws:sso:::permissionSet/ssoins-xxx/ps-developers" = {
      db_role    = "app_readwrite"
      db_targets = ["my-db"]
    }
  }

  lambda_vpc_subnet_ids         = ["subnet-aaa", "subnet-bbb"]
  lambda_vpc_security_group_ids = ["sg-xxx"]
}
```

### Build & Deploy

```bash
# Build Lambda layer
./scripts/build_layer.sh

# Deploy
terraform init
terraform apply
```

### Connect (End User)

```bash
aws sso login --profile my-profile

export RDSHOST="my-db.cluster-xxx.eu-central-1.rds.amazonaws.com"
export PGPASSWORD="$(aws rds generate-db-auth-token \
  --hostname $RDSHOST --port 5432 \
  --region eu-central-1 --username my.username)"

psql -h $RDSHOST -p 5432 -U my.username -d mydb --set=sslmode=require
```

---

## Cross-Account Setup

When Identity Center is in a management account and RDS is in a workload account:

```
Management Account              Workload Account
┌────────────────────┐         ┌─────────────────────┐
│ EventBridge        │         │ Custom Event Bus    │
│  → Enricher Lambda │────────▶│  → Step Functions   │
│    (resolve users) │         │    → Lambda → RDS   │
└────────────────────┘         └─────────────────────┘
```

The **Enricher Lambda** resolves usernames in the management account before forwarding, so the workload account needs no cross-account Identity Store access.

See [docs/cross-account.md](docs/cross-account.md) for full setup guide.

---

## Module Inputs

| Name | Description | Type | Required |
|------|-------------|------|----------|
| `identity_store_id` | AWS Identity Store ID | `string` | yes |
| `sso_instance_arn` | AWS SSO Instance ARN | `string` | yes |
| `rds_instances` | Map of RDS instances to manage | `map(object)` | yes |
| `permission_set_mappings` | Permission Set ARN → DB role mapping | `map(object)` | yes |
| `lambda_vpc_subnet_ids` | VPC subnets for Lambda (must reach RDS) | `list(string)` | yes |
| `lambda_vpc_security_group_ids` | Security groups for Lambda | `list(string)` | yes |
| `project_name` | Resource name prefix | `string` | no (default: `rica`) |
| `drift_detection_schedule` | Drift check schedule | `string` | no (default: `rate(6 hours)`) |
| `tags` | Tags for all resources | `map(string)` | no |

## Outputs

| Name | Description |
|------|-------------|
| `provisioner_function_arn` | Provisioner Lambda ARN |
| `drift_detector_function_arn` | Drift detector Lambda ARN |
| `dynamodb_table_name` | DynamoDB mapping table name |
| `eventbridge_rule_arn` | EventBridge rule ARN |
| `state_machine_arn` | Step Functions state machine ARN |

---

## Documentation

- [Architecture](docs/architecture.md)
- [Step-by-Step Guide](docs/step-by-step.md)
- [Connecting to RDS](docs/connecting.md)
- [Cross-Account Setup](docs/cross-account.md)

---

## Project Structure

```
.
├── main.tf                          # Root module composition
├── variables.tf                     # Input variables
├── outputs.tf                       # Outputs
├── versions.tf                      # Provider requirements
├── modules/
│   ├── dynamodb/                    # Permission set mapping table
│   ├── eventbridge/                 # EventBridge rules + Step Functions
│   ├── iam/                         # Lambda IAM roles & policies
│   ├── lambda/                      # Lambda functions
│   ├── cross-account-sender/        # Enricher (management account)
│   └── cross-account-receiver/      # Event bus receiver (workload account)
├── sources/lambda/
│   ├── provisioner/                 # DB user provisioning logic
│   ├── drift_detector/              # Periodic reconciliation
│   └── enricher/                    # Cross-account username resolution
├── scripts/
│   ├── build_layer.sh               # Build Lambda layer
│   └── rds-connect.sh               # Helper connection script
├── examples/
│   ├── complete/                    # Single-account example
│   └── cross-account/              # Multi-account example
└── docs/                            # Documentation
```

---

## Supported Engines

| Engine | IAM Auth Method | User Creation |
|--------|----------------|---------------|
| PostgreSQL | `GRANT rds_iam TO user` | `CREATE USER ... WITH LOGIN` |
| MySQL | `AWSAuthenticationPlugin` | `CREATE USER ... IDENTIFIED WITH AWSAuthenticationPlugin` |

---

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for development setup and guidelines.

## License

Apache-2.0 — see [LICENSE](LICENSE) for details.
