data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  table_arn  = aws_dynamodb_table.tracking.arn
  sns_arn    = "arn:aws:sns:${var.region}:${local.account_id}:pnr-tracker-*" # one topic per tracking

  # Memory/timeout/runtime below match what is live today (read from the first plan).
  # The Railkit key lives in Secrets Manager (see secrets.tf); Lambdas only get the
  # secret's NAME and read the value at runtime. Terraform never sees the value.
  #
  # TRANSITIONAL: the old RAILKIT_API_KEY env var still exists on the live functions.
  # Terraform ignores it (see ignore_changes) and the code only falls back to it if the
  # secret has no value. A follow-up change removes it once the secret is in use.
  railkit_env = {
    RAILKIT_SECRET_ID = aws_secretsmanager_secret.railkit.name
    RAILKIT_API_KEY   = "CHANGE_ME"
  }
  railkit_policy = [
    { actions = ["secretsmanager:GetSecretValue"], resources = [aws_secretsmanager_secret.railkit.arn] },
  ]

  lambdas = {
    checker = {
      name    = "pnr-status-checker" # code lives in backend/pnr-checker
      route   = "GET /pnr/{pnr}"
      runtime = "nodejs24.x"
      memory  = 128
      timeout = 30
      env     = local.railkit_env
      policy  = local.railkit_policy
    }
    track = {
      name    = "pnr-track-request"
      route   = "POST /track"
      runtime = "nodejs24.x"
      memory  = 128
      timeout = 30
      env     = merge(local.railkit_env, { TRACKING_TABLE_NAME = var.table_name })
      policy = concat(local.railkit_policy, [
        { actions = ["dynamodb:PutItem", "dynamodb:Query"], resources = [local.table_arn, "${local.table_arn}/index/PnrEmailIndex"] },
        { actions = ["sns:CreateTopic", "sns:Subscribe"], resources = [local.sns_arn] },
      ])
    }
    get = {
      name    = "pnr-get-tracking"
      route   = "GET /track/{trackingId}"
      runtime = "nodejs24.x"
      memory  = 128
      timeout = 30
      env     = { TRACKING_TABLE_NAME = var.table_name }
      policy = [
        { actions = ["dynamodb:GetItem"], resources = [local.table_arn] },
      ]
    }
    list = {
      name    = "pnr-list-tracking-by-email"
      route   = "GET /trackings"
      runtime = "nodejs22.x"
      memory  = 256
      timeout = 10
      env     = { TABLE_NAME = var.table_name }
      policy = [
        { actions = ["dynamodb:Scan"], resources = [local.table_arn] },
      ]
    }
    update = {
      name    = "pnr-update-tracking"
      route   = null # invoked by the scheduler, not the API
      runtime = "nodejs24.x"
      memory  = 128
      timeout = 30
      env     = merge(local.railkit_env, { TRACKING_TABLE_NAME = var.table_name })
      policy = concat(local.railkit_policy, [
        { actions = ["dynamodb:Scan", "dynamodb:UpdateItem"], resources = [local.table_arn] },
        { actions = ["sns:ListSubscriptionsByTopic", "sns:Publish", "sns:DeleteTopic"], resources = [local.sns_arn] },
      ])
    }
  }

  api_lambdas = { for k, v in local.lambdas : k => v if v.route != null }
}

# Placeholder package used only when Terraform has to create a function.
# Real code is deployed by .github/workflows/deploy-lambdas.yml, so the code
# attributes are ignored below.
data "archive_file" "placeholder" {
  type        = "zip"
  output_path = "${path.module}/.placeholder.zip"

  source {
    filename = "index.mjs"
    content  = "export const handler = async () => ({ statusCode: 503, body: 'not deployed yet' });\n"
  }
}

# ---- IAM: one least-privilege role per function --------------------------

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  for_each           = local.lambdas
  name               = "pnr-tracker-${each.value.name}"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "lambda_logs" {
  for_each   = local.lambdas
  role       = aws_iam_role.lambda[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda" {
  for_each = { for k, v in local.lambdas : k => v if length(v.policy) > 0 }
  name     = "access"
  role     = aws_iam_role.lambda[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [for s in each.value.policy : {
      Effect   = "Allow"
      Action   = s.actions
      Resource = s.resources
    }]
  })
}

# ---- Logs ----------------------------------------------------------------

resource "aws_cloudwatch_log_group" "lambda" {
  for_each          = local.lambdas
  name              = "/aws/lambda/${each.value.name}"
  retention_in_days = var.log_retention_days
}

# ---- Functions -----------------------------------------------------------

resource "aws_lambda_function" "this" {
  for_each = local.lambdas

  function_name = each.value.name
  role          = aws_iam_role.lambda[each.key].arn
  handler       = "index.handler"
  runtime       = each.value.runtime
  architectures = [var.lambda_architecture]
  memory_size   = each.value.memory
  timeout       = each.value.timeout

  filename         = data.archive_file.placeholder.output_path
  source_code_hash = data.archive_file.placeholder.output_base64sha256

  environment {
    variables = each.value.env
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda,
    aws_iam_role_policy_attachment.lambda_logs,
    aws_iam_role_policy.lambda,
  ]

  lifecycle {
    ignore_changes = [
      filename,
      source_code_hash,
      environment[0].variables["RAILKIT_API_KEY"],
    ]
  }
}
