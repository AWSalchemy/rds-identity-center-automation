#!/bin/bash
# RICA - Connect to RDS using IAM authentication
# Usage: ./rds-connect.sh --host <host> --port <port> --user <username> --db <database> --region <region> [--engine postgres|mysql]
set -e

ENGINE="postgres"
PORT=5432
REGION="${AWS_DEFAULT_REGION:-us-east-1}"
DB="postgres"

while [[ $# -gt 0 ]]; do
  case $1 in
    --host)    HOST="$2"; shift 2;;
    --port)    PORT="$2"; shift 2;;
    --user)    USER="$2"; shift 2;;
    --db)      DB="$2"; shift 2;;
    --region)  REGION="$2"; shift 2;;
    --engine)  ENGINE="$2"; shift 2;;
    --profile) PROFILE="--profile $2"; shift 2;;
    *) echo "Unknown option: $1"; exit 1;;
  esac
done

if [[ -z "$HOST" || -z "$USER" ]]; then
  echo "Usage: $0 --host <rds-host> --user <db-username> [--port 5432] [--db postgres] [--region us-east-1] [--engine postgres|mysql] [--profile sso-profile]"
  exit 1
fi

echo "Generating IAM auth token..."
TOKEN=$(aws rds generate-db-auth-token \
  --hostname "$HOST" \
  --port "$PORT" \
  --region "$REGION" \
  --username "$USER" \
  $PROFILE)

if [[ "$ENGINE" == "postgres" ]]; then
  echo "Connecting to PostgreSQL: $HOST:$PORT/$DB as $USER"
  PGPASSWORD="$TOKEN" psql -h "$HOST" -p "$PORT" -U "$USER" -d "$DB" --set=sslmode=require
elif [[ "$ENGINE" == "mysql" ]]; then
  echo "Connecting to MySQL: $HOST:$PORT/$DB as $USER"
  mysql -h "$HOST" -P "$PORT" -u "$USER" --password="$TOKEN" --ssl-mode=REQUIRED "$DB"
else
  echo "Unsupported engine: $ENGINE"
  exit 1
fi
