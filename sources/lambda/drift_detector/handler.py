"""RICA - Drift Detector: reconciles RDS IAM users with Identity Center state."""
import json
import logging
import os

import boto3

from db_provisioner import PostgresProvisioner, MySQLProvisioner

logger = logging.getLogger()
logger.setLevel(logging.INFO)

identitystore = boto3.client("identitystore")
sso_admin = boto3.client("sso-admin")
dynamodb = boto3.resource("dynamodb")
secretsmanager = boto3.client("secretsmanager")

IDENTITY_STORE_ID = os.environ["IDENTITY_STORE_ID"]
MAPPING_TABLE_NAME = os.environ["MAPPING_TABLE_NAME"]
RDS_INSTANCES = json.loads(os.environ["RDS_INSTANCES"])


def lambda_handler(event, context):
    """Detect and fix drift between Identity Center and RDS users."""
    table = dynamodb.Table(MAPPING_TABLE_NAME)
    mappings = table.scan()["Items"]

    # Build expected state: which usernames should exist on which targets with which roles
    expected = {}  # {target_name: {username: set(roles)}}

    for mapping in mappings:
        permission_set_arn = mapping["permission_set_arn"]
        db_role = mapping["db_role"]
        db_targets = mapping["db_targets"]

        # Get all users assigned to this permission set
        usernames = get_assigned_usernames(permission_set_arn)

        for target in db_targets:
            if target not in expected:
                expected[target] = {}
            for username in usernames:
                if username not in expected[target]:
                    expected[target][username] = set()
                expected[target][username].add(db_role)

    # Compare with actual state and reconcile
    drift_report = []

    for target_name, instance in RDS_INSTANCES.items():
        provisioner = get_provisioner(instance)
        actual_users = set(provisioner.list_iam_users())
        expected_users = set(expected.get(target_name, {}).keys())

        # Users that should exist but don't
        missing = expected_users - actual_users
        for username in missing:
            for role in expected[target_name][username]:
                provisioner.provision_user(username, role)
                drift_report.append({
                    "target": target_name,
                    "username": username,
                    "drift": "missing",
                    "action": "provisioned",
                })

        # Users that exist but shouldn't
        orphaned = actual_users - expected_users
        for username in orphaned:
            # Don't remove admin/system users
            if username in ("postgres", "admin", "rdsadmin", "master"):
                continue
            drift_report.append({
                "target": target_name,
                "username": username,
                "drift": "orphaned",
                "action": "reported",  # Only report, don't auto-remove
            })

    logger.info(f"Drift detection complete. Found {len(drift_report)} drifts.")
    return {"status": "completed", "drift_count": len(drift_report), "details": drift_report}


def get_assigned_usernames(permission_set_arn):
    """Get all usernames assigned to a permission set across all accounts."""
    usernames = []
    try:
        # List all accounts where this permission set is assigned
        paginator = sso_admin.get_paginator("list_account_assignments")
        # We need the SSO instance ARN - derive from permission set ARN
        instance_arn = extract_instance_arn(permission_set_arn)

        accounts_paginator = sso_admin.get_paginator("list_permission_set_provisioning_status")

        # List accounts for this permission set
        for page in paginator.paginate(
            InstanceArn=instance_arn,
            AccountId=boto3.client("sts").get_caller_identity()["Account"],
            PermissionSetArn=permission_set_arn,
        ):
            for assignment in page["AccountAssignments"]:
                principal_id = assignment["PrincipalId"]
                principal_type = assignment["PrincipalType"]

                if principal_type == "USER":
                    user = identitystore.describe_user(
                        IdentityStoreId=IDENTITY_STORE_ID, UserId=principal_id
                    )
                    usernames.append(user["UserName"])
                elif principal_type == "GROUP":
                    group_paginator = identitystore.get_paginator("list_group_memberships")
                    for gpage in group_paginator.paginate(
                        IdentityStoreId=IDENTITY_STORE_ID, GroupId=principal_id
                    ):
                        for membership in gpage["GroupMemberships"]:
                            user = identitystore.describe_user(
                                IdentityStoreId=IDENTITY_STORE_ID,
                                UserId=membership["MemberId"]["UserId"],
                            )
                            usernames.append(user["UserName"])
    except Exception as e:
        logger.error(f"Error resolving assignments for {permission_set_arn}: {e}")

    return list(set(usernames))


def extract_instance_arn(permission_set_arn):
    """Extract SSO instance ARN from permission set ARN."""
    # arn:aws:sso:::permissionSet/ssoins-xxx/ps-yyy -> arn:aws:sso:::instance/ssoins-xxx
    parts = permission_set_arn.split("/")
    instance_id = parts[1]
    return f"arn:aws:sso:::instance/{instance_id}"


def get_provisioner(instance):
    """Get the appropriate DB provisioner."""
    secret = secretsmanager.get_secret_value(SecretId=instance["admin_secret_arn"])
    credentials = json.loads(secret["SecretString"])

    config = {
        "host": instance["host"],
        "port": instance["port"],
        "user": credentials.get("username", "admin"),
        "password": credentials.get("password"),
        "database": credentials.get("dbname", "postgres"),
    }

    if instance["engine"] == "postgres":
        return PostgresProvisioner(config)
    return MySQLProvisioner(config)
