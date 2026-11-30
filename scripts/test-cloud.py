#!/usr/bin/env python3
import json
import os
import ssl
import subprocess
import urllib.error
import urllib.request

env = dict(os.environ, AWS_ACCESS_KEY_ID="test", AWS_SECRET_ACCESS_KEY="test", AWS_DEFAULT_REGION="us-east-1")
key = subprocess.check_output(
    ["aws", "--endpoint-url", "http://localhost:4566", "ssm", "get-parameter",
     "--name", "/local-devops-lab/api-key", "--with-decryption", "--query", "Parameter.Value", "--output", "text"],
    env=env, text=True,
).strip()
event = {"domain": "local-devops-lab.local", "client_ip": "192.0.2.1", "occurred_at": "2026-01-01T00:00:00Z"}
body = json.dumps(event, separators=(",", ":")).encode()
context = ssl.create_default_context(cafile=".local/certs/ca.crt")
for token, expected in (("invalid", 401), (key, 202), (key, 202)):
    request = urllib.request.Request(
        "https://localhost:8443/events", data=body, method="POST",
        headers={"Content-Type": "application/json", "x-api-key": token},
    )
    try:
        with urllib.request.urlopen(request, context=context, timeout=60) as response:
            status = response.status
    except urllib.error.HTTPError as error:
        status = error.code
    print(f"POST /events: {status} (expected {expected})")
    if status != expected:
        raise SystemExit("Unexpected API response")
print("Payload:", body.decode())
