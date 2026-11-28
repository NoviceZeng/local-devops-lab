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