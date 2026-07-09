"""RICA - Event Enricher Lambda (runs in management account).

Resolves Identity Store usernames and enriches the SSO event
before forwarding to workload accounts via EventBridge.
"""
import json
import logging
import os

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

identitystore = boto3.client("identitystore")
events = boto3.client("events")

IDENTITY_STORE_ID = os.environ["IDENTITY_STORE_ID"]
WORKLOAD_EVENT_BUSES = json.loads(os.environ["WORKLOAD_EVENT_BUSES"])


def lambda_handler(event, context):
    """Enrich SSO event with usernames and forward to workload accounts."""
    detail = event.get("detail", {})
    request_params = detail.get("requestParameters", {})

    principal_id = request_params.get("principalId")
    principal_type = request_params.get("principalType", "USER")

    if not principal_id:
        logger.error("No principalId in event")
        return {"status": "error"}

    # Resolve usernames
    usernames = resolve_usernames(principal_id, principal_type)

    # Enrich the event with resolved usernames
    enriched_detail = detail.copy()
    enriched_detail["resolvedUsernames"] = usernames
    enriched_detail["identityStoreId"] = IDENTITY_STORE_ID

    # Forward to each workload account's event bus
    entries = []
    for bus_arn in WORKLOAD_EVENT_BUSES:
        entries.append({
            "Source": "rica.enricher",
            "DetailType": "RICA SSO Assignment",
            "Detail": json.dumps(enriched_detail),
            "EventBusName": bus_arn,
        })

    if entries:
        # PutEvents supports max 10 entries per call
        for i in range(0, len(entries), 10):
            batch = entries[i:i + 10]
            response = events.put_events(Entries=batch)
            failed = response.get("FailedEntryCount", 0)
            if failed:
                logger.error(f"Failed to forward {failed} events: {response['Entries']}")

    logger.info(f"Forwarded event with {len(usernames)} usernames to {len(WORKLOAD_EVENT_BUSES)} buses")
    return {"status": "forwarded", "usernames": usernames, "targets": len(WORKLOAD_EVENT_BUSES)}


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
