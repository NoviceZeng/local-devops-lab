resource "aws_sqs_queue" "dead_letter" {
  name = "local-devops-lab-events-dlq"
}

resource "aws_sqs_queue" "events" {
  name                       = "local-devops-lab-events"
  visibility_timeout_seconds = 180

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dead_letter.arn
    maxReceiveCount     = 3
  })
}
