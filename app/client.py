import logging
import os
import ssl
import time
import urllib.error
import urllib.request

LOG = logging.getLogger("client")
HOSTS = ("server", "server.local-devops-lab.svc", "server.local-devops-lab.svc.cluster.local")


def poll(context):
    for host in HOSTS:
        url = f"https://{host}:5000/"
        try:
            with urllib.request.urlopen(url, context=context, timeout=5) as response:
                LOG.info("%s: %s", url, response.read().decode().strip())
        except (OSError, urllib.error.URLError) as exc:
            LOG.error("%s: %s", url, exc)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    tls = ssl.create_default_context(cafile=os.environ["CA_CERT"])
    while True:
        poll(tls)
        time.sleep(5)
