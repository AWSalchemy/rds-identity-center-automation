"""RICA - RDS Identity Center Automation Provisioner Lambda."""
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
sts = boto3.client("sts")

IDENTITY_STORE_ID = os.environ["IDENTITY_STORE_ID"]
SSO_INSTANCE_ARN = os.environ["SSO_INSTANCE_ARN"]
MAPPING_TABLE_NAME = os.environ["MAPPING_TABLE_NAME"]
RDS_INSTANCES = json.loads(os.environ["RDS_INSTANCES"])
ACCOUNT_ID = sts.get_caller_identity()["Account"]
REGION = os.environ.get("AWS_REGION", "us-east-1")


def lambda_handler(event, context):
    """Handle provision/deprovision actions from Step Functions."""
    action = event.get("action", "provision")
    sso_event = event.get("event", event)

    detail = sso_event.get("detail", {})
    request_params = detail.get("requestParameters", {})

    principal_id = request_params.get("principalId")
    principal_type = request_params.get("principalType", "USER")
    permission_set_arn = request_params.get("permissionSetArn")

    if not principal_id or not permission_set_arn:
        logger.error("Missing principalId or permissionSetArn in event")
        return {"status": "error", "message": "Missing required parameters"}

    # Use pre-resolved usernames from enricher (cross-account) or resolve locally
    resolved_usernames = detail.get("resolvedUsernames")
    if resolved_usernames:
        usernames = resolved_usernames
    else:
        usernames = resolve_usernames(principal_id, principal_type)

    if not usernames:
        return {"status": "error", "message": "Could not resolve usernames"}

    # Get DB role mapping from DynamoDB
    mapping = get_mapping(permission_set_arn)
    if not mapping:
        logger.info(f"No mapping found for permission set: {permission_set_arn}")
        return {"status": "skipped", "message": "No mapping for this permission set"}

    db_role = mapping["db_role"]
    db_targets = mapping["db_targets"]

    # Attach rds-db:connect inline policy to the permission set
    if action == "provision":
        attach_rds_connect_policy(permission_set_arn, db_targets, usernames)

    results = []
    for target_name in db_targets:
        if target_name not in RDS_INSTANCES:
            logger.warning(f"Unknown RDS target: {target_name}")
            continue

        instance = RDS_INSTANCES[target_name]
        provisioner = get_provisioner(instance)

        for username in usernames:
            if action == "provision":
                result = provisioner.provision_user(username, db_role)
            else:
                result = provisioner.deprovision_user(username, db_role)

            results.append({
                "target": target_name,
                "username": username,
                "action": action,
                "result": result,
            })
            logger.info(f"{action} user={username} role={db_role} target={target_name} result={result}")

    return {"status": "completed", "results": results}


def resolve_usernames(principal_id, principal_type):
    """Resolve Identity Store principal to list of usernames."""
    if principal_type == "USER":
        user = identitystore.describe_user(
            IdentityStoreId=IDENTITY_STORE_ID, UserId=principal_id
        )
        return [user["UserName"]]

    elif principal_type == "GROUP":
        paginator = identitystore.get_paginator("list_group_memberships")
        usernames = []
        for page in paginator.paginate(
            IdentityStoreId=IDENTITY_STORE_ID, GroupId=principal_id
        ):
            for membership in page["GroupMemberships"]:
                member_id = membership["MemberId"]["UserId"]
                user = identitystore.describe_user(
                    IdentityStoreId=IDENTITY_STORE_ID, UserId=member_id
                )
                usernames.append(user["UserName"])
        return usernames

    return []


def get_mapping(permission_set_arn):
    """Get permission set to DB role mapping from DynamoDB."""
    table = dynamodb.Table(MAPPING_TABLE_NAME)
    response = table.get_item(Key={"permission_set_arn": permission_set_arn})
    return response.get("Item")


def attach_rds_connect_policy(permission_set_arn, db_targets, usernames):
    """Attach rds-db:connect inline policy to the permission set."""
    resources = []
    for target_name in db_targets:
        if target_name not in RDS_INSTANCES:
            continue
        instance = RDS_INSTANCES[target_name]
        for username in usernames:
            resources.append(
                f"arn:aws:rds-db:{REGION}:{ACCOUNT_ID}:dbuser:*/{username}"
            )

    policy = json.dumps({
        "Version": "2012-10-17",
        "Statement": [{
            "Effect": "Allow",
            "Action": ["rds-db:connect"],
            "Resource": list(set(resources)),
        }],
    })

    try:
        sso_admin.put_inline_policy_to_permission_set(
            InstanceArn=SSO_INSTANCE_ARN,
            PermissionSetArn=permission_set_arn,
            InlinePolicy=policy,
        )
        # Reprovision to push changes to accounts
        sso_admin.provision_permission_set(
            InstanceArn=SSO_INSTANCE_ARN,
            PermissionSetArn=permission_set_arn,
            TargetType="ALL_PROVISIONED_ACCOUNTS",
        )
        logger.info(f"Attached rds-db:connect policy to {permission_set_arn}")
    except Exception as e:
        logger.error(f"Failed to attach inline policy: {e}")


def get_provisioner(instance):
    """Get the appropriate DB provisioner based on engine type."""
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
    elif instance["engine"] == "mysql":
        return MySQLProvisioner(config)
    else:
        raise ValueError(f"Unsupported engine: {instance['engine']}")
