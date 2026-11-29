resource "aws_api_gateway_rest_api" "events" {
  name = "local-devops-lab-events"
}

resource "aws_api_gateway_resource" "events" {
  rest_api_id = aws_api_gateway_rest_api.events.id
  parent_id   = aws_api_gateway_rest_api.events.root_resource_id
  path_part   = "events"
}

resource "aws_api_gateway_method" "post" {
  rest_api_id   = aws_api_gateway_rest_api.events.id
  resource_id   = aws_api_gateway_resource.events.id
  http_method   = "POST"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "ingest" {
  rest_api_id             = aws_api_gateway_rest_api.events.id
  resource_id             = aws_api_gateway_resource.events.id
  http_method             = aws_api_gateway_method.post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.ingest.invoke_arn

  lifecycle {
    ignore_changes = [timeout_milliseconds]
  }
}

resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.ingest.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "arn:aws:execute-api:${local.region}:${local.account}:${aws_api_gateway_rest_api.events.id}/*/POST/events"

  lifecycle {
    replace_triggered_by = [aws_lambda_function.ingest]
  }
}

resource "terraform_data" "api_deployment" {
  triggers_replace = [
    sha1(jsonencode([
      aws_api_gateway_rest_api.events.id,
      aws_api_gateway_resource.events.path_part,
      aws_api_gateway_method.post.http_method,
      aws_api_gateway_method.post.authorization,
      aws_api_gateway_integration.ingest.type,
      aws_api_gateway_integration.ingest.uri
    ]))
  ]

  provisioner "local-exec" {
    command = "${path.module}/../../scripts/deploy-api.sh"

    environment = {
      API_ID   = aws_api_gateway_rest_api.events.id
      REVISION = self.triggers_replace[0]
    }
  }

  depends_on = [aws_api_gateway_integration.ingest, aws_lambda_permission.api]
}
