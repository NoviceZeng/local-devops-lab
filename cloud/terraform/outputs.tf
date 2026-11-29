output "api_id" {
  value = aws_api_gateway_rest_api.events.id
}

output "queue_url" {
  value = aws_sqs_queue.events.url
}

output "mapping_id" {
  value = aws_lambda_event_source_mapping.events.uuid
}
