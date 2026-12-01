#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.docker/bin:$PATH"
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
export AWS_EC2_METADATA_DISABLED=true
if [[ -S /var/run/docker.sock ]]; then
  export DOCKER_SOCKET=/var/run/docker.sock
else
  export DOCKER_SOCKET="$HOME/.docker/run/docker.sock"
fi
[[ -S "$DOCKER_SOCKET" ]] || { echo "Docker socket unavailable: $DOCKER_SOCKET" >&2; exit 1; }
mkdir -p .local logs
umask 077
./scripts/certs.sh
if [[ ! -f .local/api-key ]]; then openssl rand -hex 32 > .local/api-key; fi
export TF_VAR_api_key
# TF_VAR_api_key → var.api_key → Floci SSM Parameter Store /local-devops-lab/api-key。
TF_VAR_api_key=$(<.local/api-key)

if [[ ! -f .local/python-deps.complete ]]; then
  rm -rf .local/python-deps
  python3 -m pip install --disable-pip-version-check --upgrade \
    --target .local/python-deps -r cloud/requirements.txt
  touch .local/python-deps.complete
fi
python3 scripts/package-lambda.py .local/python-deps
docker compose -f cloud/docker-compose.yml up -d floci
for attempt in {1..60}; do
  if aws --endpoint-url http://localhost:4566 sts get-caller-identity >/dev/null 2>&1; then break; fi
  if [[ $attempt -eq 60 ]]; then echo "Floci did not become ready" >&2; exit 1; fi
  sleep 2
done
./scripts/bootstrap-remote-state.sh
terraform -chdir=cloud/terraform init -input=false -migrate-state -force-copy
terraform -chdir=cloud/terraform apply -input=false -auto-approve -no-color | tee logs/cloud-apply.log
# Floci 1.5.1 lazily initializes its poller after a restart.
mapping_id=$(terraform -chdir=cloud/terraform output -raw mapping_id)
[[ -n "$mapping_id" ]] || { echo "Could not determine event source mapping ID" >&2; exit 1; }
aws --endpoint-url http://localhost:4566 lambda update-event-source-mapping --uuid "$mapping_id" --no-enabled >/dev/null
aws --endpoint-url http://localhost:4566 lambda update-event-source-mapping --uuid "$mapping_id" --enabled >/dev/null
api_id=$(terraform -chdir=cloud/terraform output -raw api_id)
cat > .local/cloud-nginx.conf <<EOF
server {
    listen 8443 ssl;
    ssl_certificate /certs/cloud.crt;
    ssl_certificate_key /certs/cloud.key;
    location = /events {
        proxy_set_header Host \$host;
        proxy_pass http://floci:4566/execute-api/$api_id/dev/events;
    }
}
EOF
docker compose -f cloud/docker-compose.yml up -d --force-recreate proxy
for attempt in {1..30}; do
  if curl --silent --show-error --cacert .local/certs/ca.crt \
    --output /dev/null https://localhost:8443/events; then
    exit 0
  fi
  if [[ $attempt -eq 30 ]]; then
    echo "Cloud HTTPS proxy did not become ready" >&2
    exit 1
  fi
  sleep 2
done
