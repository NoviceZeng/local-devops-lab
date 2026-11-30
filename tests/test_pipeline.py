import importlib
import json
import pathlib
import sys
import types
import unittest
from unittest.mock import patch

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "cloud/lambda"))
ingest = importlib.import_module("ingest")
processor = importlib.import_module("processor")

RAW = '{"domain":"local-devops-lab.local","client_ip":"192.0.2.1","occurred_at":"2026-01-01T00:00:00Z"}'


class ClientError(Exception):
    def __init__(self, code):
        self.response = {"Error": {"Code": code}}


class FakeCloud:
    def __init__(self):
        self.messages = []
        self.objects = {}
        self.items = {}

    def client(self, name, **kwargs):
        return self

    def get_parameter(self, Name, **kwargs):
        values = {
            "/local-devops-lab/api-key": "secret",
            "/local-devops-lab/ingest-config": json.dumps({"queue_url": "queue"}),
            "/local-devops-lab/processor-config": json.dumps({"bucket": "bucket", "table": "table"}),
        }
        return {"Parameter": {"Value": values[Name]}}

    def send_message(self, QueueUrl, MessageBody):
        self.messages.append(MessageBody)

    def put_object(self, Bucket, Key, Body, ContentType):
        self.objects[Key] = Body

    def put_item(self, TableName, Item, ConditionExpression):
        key = Item["id"]["S"]
        if key in self.items:
            raise ClientError("ConditionalCheckFailedException")
        self.items[key] = Item


class PipelineTests(unittest.TestCase):
    def setUp(self):
        botocore = types.ModuleType("botocore")
        exceptions = types.ModuleType("botocore.exceptions")
        exceptions.ClientError = ClientError
        self.modules = {"botocore": botocore, "botocore.exceptions": exceptions}

    def test_auth_validation_and_duplicate_delivery(self):
        cloud = FakeCloud()
        with patch.dict(sys.modules, self.modules), \
             patch.object(ingest, "aws_client", cloud.client), \
             patch.object(processor, "aws_client", cloud.client):
            status = ingest.handler(
                {"headers": {"X-Api-Key": "wrong"}, "body": RAW}, None
            )["statusCode"]
            self.assertEqual(status, 401)
            status = ingest.handler(
                {"headers": {"x-api-key": "secret"}, "body": "{}"}, None
            )["statusCode"]
            self.assertEqual(status, 400)
            status = ingest.handler(
                {"headers": {"x-api-key": "secret"}, "body": RAW}, None
            )["statusCode"]
            self.assertEqual(status, 202)

            record = {"Records": [{"body": cloud.messages[0]}]}
            processor.handler(record, None)
            processor.handler(record, None)

        self.assertEqual(len(cloud.objects), 1)
        self.assertEqual(len(cloud.items), 1)
        self.assertEqual(next(iter(cloud.objects.values())), RAW.encode())

    def test_storage_errors_are_not_swallowed(self):
        cloud = FakeCloud()
        cloud.put_object = lambda **kwargs: (_ for _ in ()).throw(
            RuntimeError("storage unavailable")
        )
        with patch.dict(sys.modules, self.modules), \
             patch.object(processor, "aws_client", cloud.client):
            with self.assertRaisesRegex(RuntimeError, "storage unavailable"):
                processor.handler({"Records": [{"body": RAW}]}, None)
