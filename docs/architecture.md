# Architecture

## Design Principles

RICA follows the same design principles as AWS Account Factory for Terraform (AFT):

1. **Event-driven** — No polling; reacts to Identity Center changes in real-time
2. **Declarative** — Define desired state in DynamoDB mapping table
3. **Idempotent** — Safe to re-run; won't fail on existing users
4. **Extensible** — Add new RDS instances or permission sets without code changes
5. **Drift-aware** — Periodic reconciliation ensures consistency

## Event Flow

### Provisioning (CreateAccountAssignment)

```
1. Admin assigns user/group to permission set in Identity Center
2. CloudTrail logs the CreateAccountAssignment API call
3. EventBridge rule matches the event
4. Step Functions workflow starts:
   a. Determines action type (provision/deprovision)
   b. Invokes provisioner Lambda
5. Lambda:
   a. Resolves username(s) from Identity Store (handles groups)
   b. Queries DynamoDB for permission-set → DB-role mapping
   c. Connects to target RDS instance(s) via admin credentials
   d. Creates IAM-authenticated DB user
   e. Grants mapped DB role
```

### Deprovisioning (DeleteAccountAssignment)

```
Same flow but:
- Revokes DB role from user
- Revokes rds_iam role
- Drops user if no remaining role memberships
```

### Drift Detection

```
1. CloudWatch scheduled rule triggers every N hours
2. Drift detector Lambda:
   a. Scans DynamoDB for all mappings
   b. Resolves all currently assigned users from Identity Center
   c. Queries each RDS instance for actual IAM users
   d. Compares expected vs actual state
   e. Provisions missing users
   f. Reports orphaned users (does NOT auto-delete for safety)
```

## Security

- Lambda runs in VPC to reach RDS (no public endpoint needed)
- RDS admin credentials stored in Secrets Manager
- End users authenticate via IAM (no DB passwords)
- Least-privilege IAM policies for all components
- DynamoDB PITR enabled for mapping table recovery

## Database Authentication Flow (End User)

After RICA provisions the DB user, the end user authenticates like this:

```
1. User assumes IAM role via Identity Center SSO
2. Application generates RDS IAM auth token:
   aws rds generate-db-auth-token --hostname <host> --port <port> --username <sso-username>
3. Application connects to RDS using the token as password
4. RDS validates the IAM token and maps to the provisioned DB user
```

## Supported Engines

| Engine     | IAM Auth Method                | User Creation                    |
|------------|-------------------------------|----------------------------------|
| PostgreSQL | `GRANT rds_iam TO user`       | `CREATE USER ... WITH LOGIN`     |
| MySQL      | `AWSAuthenticationPlugin`     | `CREATE USER ... IDENTIFIED WITH AWSAuthenticationPlugin` |
