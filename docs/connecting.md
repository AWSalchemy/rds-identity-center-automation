# Connecting to RDS

After your Identity Center administrator assigns you to a permission set, RICA automatically provisions your database user. Follow these steps to connect.

## Prerequisites

- AWS CLI v2 installed
- SSO profile configured (`aws configure sso`)
- `psql` (PostgreSQL) or `mysql` (MySQL) client installed

## Step 1: Login via SSO

```bash
aws sso login --profile your-sso-profile
```

## Step 2: Connect

### Option A: Helper Script

```bash
./scripts/rds-connect.sh \
  --host mydb.cluster-xxx.us-east-1.rds.amazonaws.com \
  --user your.username \
  --db mydb \
  --region us-east-1 \
  --engine postgres \
  --profile your-sso-profile
```

### Option B: Manual

**PostgreSQL:**
```bash
export RDSHOST="mydb.cluster-xxx.us-east-1.rds.amazonaws.com"
export PGPASSWORD="$(aws rds generate-db-auth-token \
  --hostname $RDSHOST \
  --port 5432 \
  --region us-east-1 \
  --username your.username \
  --profile your-sso-profile)"

psql -h $RDSHOST -p 5432 -U your.username -d mydb --set=sslmode=require
```

**MySQL:**
```bash
export RDSHOST="mydb.cluster-xxx.us-east-1.rds.amazonaws.com"
TOKEN="$(aws rds generate-db-auth-token \
  --hostname $RDSHOST \
  --port 3306 \
  --region us-east-1 \
  --username your.username \
  --profile your-sso-profile)"

mysql -h $RDSHOST -P 3306 -u your.username --password="$TOKEN" --ssl-mode=REQUIRED mydb
```

## Notes

- IAM auth tokens expire after **15 minutes** but active connections are not terminated
- SSL/TLS is required for IAM authentication
- Your DB username matches your Identity Center username
- Download the [RDS CA bundle](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html) if you need to verify the server certificate
