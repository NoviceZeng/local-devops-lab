import importlib.util
import pathlib
import socket
import ssl
import subprocess
import tempfile
import threading
import unittest
from http.server import ThreadingHTTPServer

path = pathlib.Path(__file__).resolve().parents[1] / "app/server.py"
spec = importlib.util.spec_from_file_location("local-devops-lab_server", path)
server_module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(server_module)


class ServerTLSTests(unittest.TestCase):
    def test_certificate_names_and_response(self):
        with tempfile.TemporaryDirectory() as directory:
            cert = f"{directory}/server.crt"
            key = f"{directory}/server.key"
            subprocess.run(
                [
                    "openssl",
                    "req",
                    "-x509",
                    "-newkey",
                    "rsa:2048",
                    "-nodes",
                    "-days",
                    "1",
                    "-keyout",
                    key,
                    "-out",
                    cert,
                    "-subj",
                    "/CN=server",
                    "-addext",
                    "subjectAltName=DNS:server,DNS:server.local-devops-lab.svc,DNS:server.local-devops-lab.svc.cluster.local",
                ],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

            server = ThreadingHTTPServer(
                ("127.0.0.1", 0), server_module.Handler
            )
            tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            tls.load_cert_chain(cert, key)
            server.socket = tls.wrap_socket(server.socket, server_side=True)
            thread = threading.Thread(target=server.serve_forever)
            thread.start()

            try:
                context = ssl.create_default_context(cafile=cert)
                hostnames = (
                    "server",
                    "server.local-devops-lab.svc",
                    "server.local-devops-lab.svc.cluster.local",
                )
                for hostname in hostnames:
                    with socket.create_connection(server.server_address, timeout=5) as raw:
                        with context.wrap_socket(
                            raw, server_hostname=hostname
                        ) as connection:
                            connection.sendall(
                                f"GET / HTTP/1.0\r\nHost: {hostname}\r\n\r\n".encode()
                            )
                            response = b""
                            while True:
                                part = connection.recv(4096)
                                if not part:
                                    break
                                response += part
                            expected = (
                                f"Domain: {hostname}, Client IP: 127.0.0.1"
                            ).encode()
                            self.assertIn(expected, response)

                with socket.create_connection(server.server_address, timeout=5) as raw:
                    with self.assertRaises(ssl.SSLCertVerificationError):
                        context.wrap_socket(raw, server_hostname="wrong.example")
            finally:
                server.shutdown()
                thread.join()
                server.server_close()
