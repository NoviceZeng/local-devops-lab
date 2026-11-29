resource "aws_s3_bucket" "archive" {
  bucket = "local-devops-lab-events-local-archive"
}

resource "aws_dynamodb_table" "events" {
  name         = "local-devops-lab-events"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }
}
