import base64
import binascii
import hmac
import json
from common import aws_client, parse_event


def handler(event, context):
    ssm = aws_client("ssm")
    key = ssm.get_parameter(Name="/local-devops-lab/api-key", WithDecryption=True)["Parameter"]["Value"]
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    supplied = headers.get("x-api-key", "")
    if not isinstance(supplied, str) or not hmac.compare_digest(supplied.encode(), key.encode()):
        print("Rejected event: invalid API key")
        return {"statusCode": 401, "body": "Unauthorized"}

    try:
        raw = event["body"]
        if event.get("isBase64Encoded"):
            raw = base64.b64decode(raw, validate=True).decode("utf-8")
        if not isinstance(raw, str):
            raise ValueError("body must be text")
        _, digest, _ = parse_event(raw)
    except (KeyError, TypeError, ValueError, UnicodeError, binascii.Error):
        print("Rejected event: invalid payload")
        return {"statusCode": 400, "body": "Invalid event"}

    config = json.loads(ssm.get_parameter(Name="/local-devops-lab/ingest-config")["Parameter"]["Value"])
    aws_client("sqs").send_message(
        QueueUrl=config["queue_url"], MessageBody=raw
    )
    print(f"Accepted event {digest}")
    return {"statusCode": 202, "body": "Accepted"}
