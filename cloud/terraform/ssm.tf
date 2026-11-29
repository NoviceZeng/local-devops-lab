resource "aws_ssm_parameter" "api_key" {
  name  = "/local-devops-lab/api-key"
  type  = "SecureString"
  value = var.api_key
}

resource "aws_ssm_parameter" "ingest_config" {
  name = "/local-devops-lab/ingest-config"
  type = "String"

  value = jsonencode({
    queue_url = "http://floci:4566/${local.account}/${aws_sqs_queue.events.name}"
  })
}

resource "aws_ssm_parameter" "processor_config" {
  name = "/local-devops-lab/processor-config"
  type = "String"

  value = jsonencode({
    bucket = aws_s3_bucket.archive.bucket
    table  = aws_dynamodb_table.events.name
  })
}
