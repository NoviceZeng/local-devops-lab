resource "terraform_data" "lambda_package" {
  input = filebase64sha256("../../.local/function.zip")
}

resource "aws_lambda_function" "ingest" {
  function_name    = "local-devops-lab-ingest"
  role             = aws_iam_role.ingest.arn
  handler          = "ingest.handler"
  runtime          = "python3.12"
  filename         = "../../.local/function.zip"
  source_code_hash = filebase64sha256("../../.local/function.zip")
  timeout          = 30

  environment {
    variables = {
      AWS_ENDPOINT_URL = "http://floci:4566"
    }
  }

  lifecycle {
    replace_triggered_by = [terraform_data.lambda_package]
  }

  depends_on = [aws_iam_role_policy.ingest, aws_cloudwatch_log_group.ingest]
}

resource "aws_lambda_function" "processor" {
  function_name    = "local-devops-lab-processor"
  role             = aws_iam_role.processor.arn
  handler          = "processor.handler"
  runtime          = "python3.12"
  filename         = "../../.local/function.zip"
  source_code_hash = filebase64sha256("../../.local/function.zip")
  timeout          = 30

  environment {
    variables = {
      AWS_ENDPOINT_URL = "http://floci:4566"
    }
  }

  lifecycle {
    replace_triggered_by = [terraform_data.lambda_package]
  }

  depends_on = [aws_iam_role_policy.processor, aws_cloudwatch_log_group.processor]
}

resource "aws_lambda_event_source_mapping" "events" {
  event_source_arn = aws_sqs_queue.events.arn
  function_name    = aws_lambda_function.processor.arn
  batch_size       = 1

  lifecycle {
    replace_triggered_by = [aws_lambda_function.processor]
  }
}
