#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.docker/bin:$PATH"
export KUBECONFIG="$PWD/.local/kubeconfig"
mkdir -p .local
./scripts/certs.sh

if ! kind get clusters | grep -Fxq local-devops-lab-lab; then
  kind create cluster --name local-devops-lab-lab --image kindest/node:v1.33.1 --config k8s/kind.yaml --wait 180s
else
  kind export kubeconfig --name local-devops-lab-lab
fi
docker build -f app/Dockerfile.server -t local-devops-lab-server:local .
docker build -f app/Dockerfile.client -t local-devops-lab-client:local .
# Upload impage to kind cluster named local-devops-lab-lab
kind load docker-image --name local-devops-lab-lab local-devops-lab-server:local local-devops-lab-client:local

kubectl apply -f k8s/ingress-nginx-v1.12.2.yaml
kubectl -n ingress-nginx patch configmap ingress-nginx-controller --type merge \
  -p '{"data":{"use-forwarded-headers":"true","enable-real-ip":"true","proxy-real-ip-cidr":"0.0.0.0/0"}}'
kubectl -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=600s
# The command blocks until both jobs complete successfully or five minutes (300s) pass. 
kubectl -n ingress-nginx wait --for=condition=complete job/ingress-nginx-admission-create job/ingress-nginx-admission-patch --timeout=300s
# This makes the setup script safe to run repeatedly.
kubectl create namespace local-devops-lab --dry-run=client -o yaml | kubectl apply -f -
kubectl -n local-devops-lab create secret generic server-tls \
  --from-file=tls.crt=.local/certs/server.crt \
  --from-file=tls.key=.local/certs/server.key \
  --from-file=ca.crt=.local/certs/ca.crt --dry-run=client -o yaml | kubectl apply -f -
kubectl -n local-devops-lab create configmap server-ca --from-file=ca.crt=.local/certs/ca.crt \
  --dry-run=client -o yaml | kubectl apply -f -
if [[ -f .local/api-key ]]; then
  kubectl -n local-devops-lab create secret generic cloud-api-key \
    --from-literal="api-key=$(<.local/api-key)" \
    --dry-run=client -o yaml | kubectl apply -f -
fi
kubectl apply -f k8s/resources.yaml
if [[ -f .local/api-key ]]; then
  api_key_hash=$(printf '%s' "$(<.local/api-key)" | shasum -a 256 | awk '{print $1}')
  kubectl -n local-devops-lab patch deployment server --type merge \
    -p "{\"spec\":{\"template\":{\"metadata\":{\"annotations\":{\"cloud-api-key-hash\":\"$api_key_hash\"}}}}}"
fi
kubectl -n local-devops-lab rollout status deployment/server --timeout=180s
kubectl -n local-devops-lab rollout status deployment/client --timeout=180s
