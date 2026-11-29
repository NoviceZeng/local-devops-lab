resource "aws_cloudwatch_log_group" "ingest" {
  name              = "/aws/lambda/local-devops-lab-ingest"
  retention_in_days = 7
}

resource "aws_cloudwatch_log_group" "processor" {
  name              = "/aws/lambda/local-devops-lab-processor"
  retention_in_days = 7
}
