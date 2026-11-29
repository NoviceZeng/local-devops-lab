#!/usr/bin/env bash
set -euo pipefail
: "${API_ID:?}" "${REVISION:?}"
endpoint=http://localhost:4566
description="local-devops-lab-$REVISION"
deployment=$(aws --endpoint-url "$endpoint" apigateway get-deployments \
  --rest-api-id "$API_ID" --query "items[?description=='$description'].id | [0]" --output text)
if [[ "$deployment" == None ]]; then
  deployment=$(aws --endpoint-url "$endpoint" apigateway create-deployment \
    --rest-api-id "$API_ID" --description "$description" --query id --output text)
fi
stage=$(aws --endpoint-url "$endpoint" apigateway get-stages \
  --rest-api-id "$API_ID" --query "item[?stageName=='dev'].deploymentId | [0]" --output text)
if [[ "$stage" == None ]]; then
  aws --endpoint-url "$endpoint" apigateway create-stage --rest-api-id "$API_ID" \
    --stage-name dev --deployment-id "$deployment" >/dev/null
elif [[ "$stage" != "$deployment" ]]; then
  aws --endpoint-url "$endpoint" apigateway update-stage --rest-api-id "$API_ID" \
    --stage-name dev --patch-operations "op=replace,path=/deploymentId,value=$deployment" >/dev/null
fi
