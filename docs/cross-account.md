# Cross-Account Setup

When Identity Center is in a different account (typically management account) than your RDS instances (workload accounts), you need cross-account EventBridge forwarding.

## Architecture

```
Management Account                        Workload Account
(Identity Center)                         (RDS)
┌──────────────────────┐                 ┌──────────────────────────┐
│                      │                 │                          │
│ CloudTrail           │                 │  Custom Event Bus        │
│   → EventBridge Rule │────PutEvents───▶│    → EventBridge Rule    │
│     (sso-forward)    │                 │      → Step Functions    │
│                      │                 │        → Lambda → RDS    │
└──────────────────────┘                 └──────────────────────────┘
```

## How It Works

1. SSO assignment event occurs in management account
2. EventBridge rule triggers the **enricher Lambda** in management account
3. Enricher resolves `principalId` → actual usernames via Identity Store API
4. Enricher forwards enriched event (with `resolvedUsernames`) to workload account's custom event bus
5. Workload account's event bus has a policy allowing management account to put events
6. Rule on custom bus triggers the RICA Step Functions workflow
7. Lambda provisions the DB user on RDS (uses pre-resolved usernames, no cross-account Identity Store access needed)

## Deployment Steps

### Step 1: Workload Account (where RDS is)

Deploy RICA + receiver module:

```hcl
module "rica" {
  source = "github.com/your-org/rds-identity-center-automation"
  # ... normal RICA config ...
}

module "rica_receiver" {
  source = "github.com/your-org/rds-identity-center-automation//modules/cross-account"

  project_name          = "rica"
  region                = "eu-central-1"
  management_account_id = "111111111111"  # your management account
  state_machine_arn     = module.rica.state_machine_arn
}
```

### Step 2: Management Account (where Identity Center is)

Deploy sender module:

```hcl
module "rica_sender" {
  source = "github.com/your-org/rds-identity-center-automation//modules/cross-account"

  project_name         = "rica"
  region               = "eu-central-1"
  workload_account_ids = ["222222222222", "333333333333"]  # accounts with RDS
}
```

## Multi-Account Fan-Out

You can forward to multiple workload accounts. Each workload account independently:
- Has its own DynamoDB mapping table
- Decides which permission sets map to which DB roles
- Manages its own RDS instances

```
                    ┌─── Workload Account A (app-db)
Management ────────┼─── Workload Account B (analytics-db)
                    └─── Workload Account C (keycloak-db)
```

## IAM Permissions

The sender needs `events:PutEvents` on the workload account's event bus.
The receiver's event bus policy allows the management account to put events.

No cross-account IAM role assumption is needed — EventBridge handles it natively.

## Important Notes

- The enricher Lambda in management account resolves usernames BEFORE forwarding, so workload account Lambda does NOT need cross-account access to Identity Store.
- If a group is assigned, the enricher resolves all group members at that point in time.
- The enriched event contains a `resolvedUsernames` array that the provisioner Lambda uses directly.
