#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.docker/bin:$PATH"
export KUBECONFIG="$PWD/.local/kubeconfig"
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
mkdir -p logs
kubectl -n local-devops-lab rollout status deployment/server --timeout=120s
kubectl -n local-devops-lab rollout status deployment/client --timeout=120s
sleep 7
kubectl -n local-devops-lab logs deployment/client --tail=100 | tee logs/client-verification.log

# Verify successful responses for the namespace-local, service, and fully qualified DNS names.
for host in server server.local-devops-lab.svc server.local-devops-lab.svc.cluster.local; do
  grep -F "https://$host:5000/: Domain:" logs/client-verification.log >/dev/null
done
curl --fail --silent --show-error \
  -H 'Host: local-devops-lab.local' http://127.0.0.1:18080/ |
  tee logs/ingress-verification.log
python3 scripts/test-cloud.py | tee logs/cloud-request.log
digest=$(python3 -c 'import hashlib,json; print(hashlib.sha256(json.dumps({"domain":"local-devops-lab.local","client_ip":"192.0.2.1","occurred_at":"2026-01-01T00:00:00Z"},separators=(",",":")).encode()).hexdigest())')
queue_url=$(terraform -chdir=cloud/terraform output -raw queue_url)
dlq_url="http://localhost:4566/000000000000/local-devops-lab-events-dlq"
for attempt in {1..90}; do
  item=$(aws --endpoint-url http://localhost:4566 dynamodb get-item --table-name local-devops-lab-events --key "{\"id\":{\"S\":\"$digest\"}}" --query 'Item.id.S' --output text)
  counts=$(aws --endpoint-url http://localhost:4566 sqs get-queue-attributes --queue-url "$queue_url" --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible --query '[Attributes.ApproximateNumberOfMessages, Attributes.ApproximateNumberOfMessagesNotVisible]' --output text)
  dlq_counts=$(aws --endpoint-url http://localhost:4566 sqs get-queue-attributes --queue-url "$dlq_url" --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible --query '[Attributes.ApproximateNumberOfMessages, Attributes.ApproximateNumberOfMessagesNotVisible]' --output text)
  if [[ "$item" == "$digest" && "$counts" == $'0\t0' && "$dlq_counts" == $'0\t0' ]] && aws --endpoint-url http://localhost:4566 s3api head-object --bucket local-devops-lab-events-local-archive --key "events/2026/01/01/$digest.json" >/dev/null 2>&1; then
    echo "Both event copies drained from SQS; the deterministic DynamoDB and S3 keys exist and the DLQ is empty"
    exit 0
  fi
  sleep 2
done
echo "Event was not persisted before timeout" >&2
exit 1
