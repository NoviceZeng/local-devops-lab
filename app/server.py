import concurrent.futures
import datetime
import json
import logging
import os
import ssl
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOG = logging.getLogger("server")
EXECUTOR = concurrent.futures.ThreadPoolExecutor(max_workers=4)


def build_cloud_event(host, client_ip):
    return json.dumps(
        {
            "domain": host.split(":", 1)[0],
            "client_ip": client_ip,
            "occurred_at": datetime.datetime.now(datetime.timezone.utc)
            .isoformat(timespec="seconds")
            .replace("+00:00", "Z"),
        },
        separators=(",", ":"),
    ).encode("utf-8")


def ship_cloud_event(payload):
    endpoint = os.environ.get("CLOUD_ENDPOINT")
    api_key = os.environ.get("CLOUD_API_KEY")
    ca_cert = os.environ.get("CLOUD_CA_CERT")
    if not endpoint or not api_key or not ca_cert:
        return

    request = urllib.request.Request(
        endpoint,
        data=payload,
        method="POST",
        headers={"Content-Type": "application/json", "x-api-key": api_key},
    )
    try:
        context = ssl.create_default_context(cafile=ca_cert)
        with urllib.request.urlopen(request, context=context, timeout=15) as response:
            LOG.info("Cloud event shipped: %s", response.status)
    except (OSError, urllib.error.URLError) as exc:
        LOG.error("Cloud event failed: %s", exc)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        host = self.headers.get("Host", "")
        forwarded_for = self.headers.get("X-Forwarded-For", "")
        client_ip = forwarded_for.split(",", 1)[0].strip() or self.client_address[0]
        body = f"Domain: {host}, Client IP: {client_ip}\n".encode()
        if forwarded_for:
            EXECUTOR.submit(ship_cloud_event, build_cloud_event(host, client_ip))
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    server = ThreadingHTTPServer(("0.0.0.0", 5000), Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(os.environ["TLS_CERT"], os.environ["TLS_KEY"])
    server.socket = context.wrap_socket(server.socket, server_side=True)
    server.serve_forever()
