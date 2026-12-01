#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.docker/bin:$PATH"
export KUBECONFIG="$PWD/.local/kubeconfig"
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
export AWS_EC2_METADATA_DISABLED=true
mkdir -p dump-cluster dump-cloud logs
kubectl get nodes -o yaml > dump-cluster/nodes.yaml
kubectl get namespace local-devops-lab -o yaml > dump-cluster/namespace.yaml
kubectl -n local-devops-lab get deployments,replicasets,pods,services,endpointslices,ingresses,configmaps -o yaml > dump-cluster/local-devops-lab.yaml
kubectl -n local-devops-lab get secrets -o wide > dump-cluster/secrets.txt
kubectl get events -A -o yaml > dump-cluster/events.yaml
kubectl -n ingress-nginx get deployments,replicasets,pods,services,configmaps,jobs -o yaml > dump-cluster/ingress.yaml
kubectl -n local-devops-lab logs deployment/client --all-pods=true --prefix --tail=200 > logs/k8s-client.log
kubectl -n local-devops-lab logs deployment/server --all-pods=true --prefix --tail=200 > logs/k8s-server.log
kubectl -n ingress-nginx logs deployment/ingress-nginx-controller --all-pods=true --prefix --tail=300 |
  sed 's/[[:blank:]]*$//' > logs/k8s-ingress.log
aws --endpoint-url http://localhost:4566 s3 ls s3://local-devops-lab-events-local-archive --recursive > dump-cloud/s3.txt
aws --endpoint-url http://localhost:4566 dynamodb scan --table-name local-devops-lab-events > dump-cloud/dynamodb.json
queue_url=$(terraform -chdir=cloud/terraform output -raw queue_url)
aws --endpoint-url http://localhost:4566 sqs get-queue-attributes --queue-url "$queue_url" --attribute-names All > dump-cloud/queue.json
aws --endpoint-url http://localhost:4566 sqs get-queue-attributes \
  --queue-url http://localhost:4566/000000000000/local-devops-lab-events-dlq \
  --attribute-names All > dump-cloud/dlq.json
terraform -chdir=cloud/terraform state list > dump-cloud/terraform-resources.txt
terraform -chdir=cloud/terraform show -no-color > dump-cloud/terraform-show.txt
aws --endpoint-url http://localhost:4566 s3 ls \
  s3://local-devops-lab-terraform-state --recursive > dump-cloud/terraform-state-s3.txt
aws --endpoint-url http://localhost:4566 dynamodb scan \
  --table-name local-devops-lab-terraform-locks > dump-cloud/terraform-locks.json
DOCKER_SOCKET="${DOCKER_SOCKET:-$HOME/.docker/run/docker.sock}" \
  docker compose -f cloud/docker-compose.yml logs --tail=300 --no-color floci |
  sed 's/[[:blank:]]*$//' > logs/floci.log
DOCKER_SOCKET="${DOCKER_SOCKET:-$HOME/.docker/run/docker.sock}" \
  docker compose -f cloud/docker-compose.yml logs --tail=300 --no-color proxy |
  sed 's/[[:blank:]]*$//' > logs/cloud-proxy.log
for function in local-devops-lab-ingest local-devops-lab-processor; do
  group="/aws/lambda/$function"
  events=$(aws --endpoint-url http://localhost:4566 logs describe-log-streams \
    --log-group-name "$group" --query 'logStreams[].logStreamName' --output text |
    tr '\t' '\n' |
    while IFS= read -r stream; do
      [[ -n "$stream" && "$stream" != "None" ]] || continue
      aws --endpoint-url http://localhost:4566 logs get-log-events \
        --log-group-name "$group" --log-stream-name "$stream" \
        --query 'events[].message' --output text
    done | tail -100)
  if [[ -n "$events" ]]; then
    printf '%s\n' "$events" > "logs/$function.log"
  else
    printf 'No CloudWatch log events returned for %s. See logs/cloud-request.log for request/response evidence.\n' \
      "$function" > "logs/$function.log"
  fi
done
