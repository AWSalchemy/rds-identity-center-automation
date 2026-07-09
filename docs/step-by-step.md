# RICA - Step-by-Step Guide

## Prerequisites (One-Time Setup)

### 1. Enable IAM Authentication on RDS

```bash
aws rds modify-db-cluster \
  --db-cluster-identifier my-cluster \
  --enable-iam-database-authentication \
  --apply-immediately
```

### 2. Store RDS Admin Credentials in Secrets Manager

```bash
aws secretsmanager create-secret \
  --name rica/app-db-admin \
  --secret-string '{"username":"admin","password":"<password>","dbname":"postgres"}'
```

### 3. Create Database Roles (Manual, One-Time)

```sql
-- PostgreSQL
CREATE ROLE readonly;
GRANT CONNECT ON DATABASE mydb TO readonly;
GRANT USAGE ON SCHEMA public TO readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO readonly;

CREATE ROLE app_readwrite;
GRANT CONNECT ON DATABASE mydb TO app_readwrite;
GRANT USAGE ON SCHEMA public TO app_readwrite;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO app_readwrite;
```

---

## Deployment

### 4. Terraform Apply

```hcl
module "rica" {
  source = "github.com/AWSalchemy/rds-identity-center-automation"

  identity_store_id = "d-1234567890"
  sso_instance_arn  = "arn:aws:sso:::instance/ssoins-1234567890abcdef"

  rds_instances = {
    "app-db" = {
      host             = "app-db.cluster-xxx.eu-west-1.rds.amazonaws.com"
      port             = 5432
      engine           = "postgres"
      admin_secret_arn = "arn:aws:secretsmanager:eu-west-1:111111111111:secret:rica/app-db-admin"
    }
  }

  permission_set_mappings = {
    "arn:aws:sso:::permissionSet/ssoins-xxx/ps-developers" = {
      db_role    = "app_readwrite"
      db_targets = ["app-db"]
    }
    "arn:aws:sso:::permissionSet/ssoins-xxx/ps-readonly" = {
      db_role    = "readonly"
      db_targets = ["app-db"]
    }
  }

  lambda_vpc_subnet_ids         = ["subnet-aaa", "subnet-bbb"]
  lambda_vpc_security_group_ids = ["sg-xxx"]
}
```

```bash
terraform init
./scripts/build_layer.sh
terraform apply
```

This creates:
- DynamoDB mapping table (permission_set → db_role)
- Lambda functions (provisioner + drift detector)
- EventBridge rules (SSO events + drift schedule)
- Step Functions state machine
- IAM roles/policies

---

## Runtime Flow (Automatic)

### 5. Admin Assigns a Permission Set in Identity Center

```
Identity Center Console → Users/Groups → Assign → Permission Set
```

Or via CLI:
```bash
aws sso-admin create-account-assignment \
  --instance-arn "arn:aws:sso:::instance/ssoins-xxx" \
  --target-id "111111111111" \
  --target-type AWS_ACCOUNT \
  --permission-set-arn "arn:aws:sso:::permissionSet/ssoins-xxx/ps-developers" \
  --principal-type USER \
  --principal-id "user-id-from-identity-store"
```

### 6. CloudTrail Captures the Event

```json
{
  "eventSource": "sso.amazonaws.com",
  "eventName": "CreateAccountAssignment",
  "requestParameters": {
    "principalId": "xxx-user-id",
    "principalType": "USER",
    "permissionSetArn": "arn:aws:sso:::permissionSet/ssoins-xxx/ps-developers"
  }
}
```

### 7. EventBridge Rule Matches → Step Functions Starts

```
EventBridge Rule (source: aws.sso, eventName: CreateAccountAssignment)
    → Step Functions Execution starts
```

### 8. Step Functions → Lambda Provisioner

Step Functions determines the action (provision/deprovision) and invokes Lambda:

```json
{
  "action": "provision",
  "event": { "detail": { ... } }
}
```

### 9. Lambda Provisioner Does 3 Things:

**9a. Resolve Username**
```
Identity Store API → describe_user(principalId) → "john.doe@company.com"
```

**9b. Create User on RDS**
```sql
-- Retrieves admin credentials from Secrets Manager
-- Connects to RDS as admin
CREATE USER "john.doe@company.com" WITH LOGIN;
GRANT rds_iam TO "john.doe@company.com";
GRANT app_readwrite TO "john.doe@company.com";
```

**9c. Attach rds-db:connect Policy to Permission Set**
```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": ["rds-db:connect"],
    "Resource": ["arn:aws:rds-db:eu-west-1:111111111111:dbuser:*/john.doe@company.com"]
  }]
}
```
+ Permission Set reprovision (to propagate the policy)

---

## End-User Connection

### 10. Developer Connects

```bash
# SSO login
aws sso login --profile my-sso-profile

# Connect
./scripts/rds-connect.sh \
  --host app-db.cluster-xxx.eu-west-1.rds.amazonaws.com \
  --user john.doe@company.com \
  --db mydb \
  --region eu-west-1 \
  --profile my-sso-profile
```

What happens under the hood:
```
aws rds generate-db-auth-token → 15-minute token
psql --password=<token> → RDS validates IAM token → maps to DB user → connected
```

---

## Deprovisioning (Automatic)

### 11. Admin Removes the Assignment

```
Identity Center → Remove user from permission set
```

### 12. Same Flow in Reverse:

```
CloudTrail (DeleteAccountAssignment)
  → EventBridge
    → Step Functions (action: deprovision)
      → Lambda:
          REVOKE app_readwrite FROM "john.doe@company.com";
          REVOKE rds_iam FROM "john.doe@company.com";
          DROP USER IF EXISTS "john.doe@company.com";
```

---

## Drift Detection (Periodic)

### 13. Every 6 Hours (Configurable):

```
CloudWatch Schedule → Drift Detector Lambda:
  1. Reads all mappings from DynamoDB
  2. Gets all assigned users from Identity Center
  3. Gets all IAM users from RDS
  4. Compares:
     - Missing users → automatically creates them
     - Orphaned users → reports (does not delete for safety)
```

---

## Summary Diagram

```
┌──────────────────────────────────────────────────────────────────────┐
│                         ADMIN ACTION                                  │
│  Identity Center: Assign user to Permission Set                      │
└──────────────────────────────┬───────────────────────────────────────┘
                               │
                               ▼
┌──────────────────────────────────────────────────────────────────────┐
│  CloudTrail → EventBridge → Step Functions → Lambda                  │
│                                                                      │
│  Lambda does:                                                        │
│    1. Resolve username from Identity Store                           │
│    2. CREATE USER + GRANT rds_iam on RDS                            │
│    3. PUT inline policy (rds-db:connect) on Permission Set          │
└──────────────────────────────┬───────────────────────────────────────┘
                               │
                               ▼
┌──────────────────────────────────────────────────────────────────────┐
│                        END-USER ACTION                                │
│  aws sso login → generate-db-auth-token → psql/mysql connect        │
└──────────────────────────────────────────────────────────────────────┘
```
