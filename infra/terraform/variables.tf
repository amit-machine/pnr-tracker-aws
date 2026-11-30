variable "region" {
  description = "AWS region everything lives in."
  type        = string
  default     = "ap-south-1"
}

variable "table_name" {
  description = "DynamoDB table holding tracking requests."
  type        = string
  default     = "pnr-tracking"
}

variable "cors_allowed_origins" {
  description = "Origins allowed to call the API from a browser (the Amplify site and local dev)."
  type        = list(string)
  default = [
    "https://main.d321bth21mrx57.amplifyapp.com",
    "http://localhost:5173",
  ]
}

variable "lambda_runtime" {
  description = "Node.js runtime for all functions (CI builds with Node 22)."
  type        = string
  default     = "nodejs22.x"
}

variable "lambda_architecture" {
  description = "Lambda CPU architecture. Check the live functions before the first apply."
  type        = string
  default     = "x86_64"
}

variable "log_retention_days" {
  description = "CloudWatch log retention for every Lambda."
  type        = number
  default     = 30
}

variable "schedule_expression" {
  description = "How often pnr-update-tracking runs."
  type        = string
  default     = "rate(30 minutes)"
}

variable "enable_dynamodb_pitr" {
  description = "Point-in-time recovery for the tracking table (small cost, cheap insurance)."
  type        = bool
  default     = true
}
