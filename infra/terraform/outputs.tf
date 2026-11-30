output "api_url" {
  description = "Base URL for VITE_API_BASE_URL (Amplify environment variable)."
  value       = aws_apigatewayv2_api.this.api_endpoint
}

output "table_name" {
  value = aws_dynamodb_table.tracking.name
}

output "lambda_functions" {
  value = { for k, f in aws_lambda_function.this : k => f.function_name }
}
