import datetime
import hashlib
import ipaddress
import json
import os


def aws_client(service):
    import boto3
    from botocore import UNSIGNED
    from botocore.config import Config

    return boto3.client(service, endpoint_url=os.environ["AWS_ENDPOINT_URL"], config=Config(signature_version=UNSIGNED))


def parse_event(raw):
    event = json.loads(raw)
    if not isinstance(event, dict):
        raise ValueError("event must be an object")
    domain = event.get("domain")
    address = event.get("client_ip")
    timestamp = event.get("occurred_at")
    if not all(isinstance(value, str) and value for value in (domain, address, timestamp)):
        raise ValueError("domain, client_ip and occurred_at must be nonempty strings")
    ipaddress.ip_address(address)
    parsed = datetime.datetime.fromisoformat(timestamp.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        raise ValueError("occurred_at must include a timezone")
    date = parsed.astimezone(datetime.timezone.utc).strftime("%Y/%m/%d")
    return event, hashlib.sha256(raw.encode("utf-8")).hexdigest(), date
