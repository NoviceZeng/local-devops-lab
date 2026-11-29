import json
import logging
from common import aws_client, parse_event

LOG = logging.getLogger(__name__)
LOG.setLevel(logging.INFO)


def handler(event, context):
    from botocore.exceptions import ClientError

    ssm = aws_client("ssm")
    config = json.loads(ssm.get_parameter(Name="/local-devops-lab/processor-config")["Parameter"]["Value"])
    s3 = aws_client("s3")
    dynamodb = aws_client("dynamodb")
    for record in event["Records"]:
        raw = record["body"]
        payload, digest, date = parse_event(raw)
        key = f"events/{date}/{digest}.json"
        s3.put_object(Bucket=config["bucket"], Key=key, Body=raw.encode("utf-8"), ContentType="application/json")
        try:
            dynamodb.put_item(
                TableName=config["table"],
                Item={
                    "id": {"S": digest},
                    "domain": {"S": payload["domain"]},
                    "client_ip": {"S": payload["client_ip"]},
                    "occurred_at": {"S": payload["occurred_at"]},
                    "s3_key": {"S": key},
                },
                ConditionExpression="attribute_not_exists(id)",
            )
        except ClientError as exc:
            if exc.response["Error"]["Code"] != "ConditionalCheckFailedException":
                raise
        LOG.info("Processed event %s", digest)
