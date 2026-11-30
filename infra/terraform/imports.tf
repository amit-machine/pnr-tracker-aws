# Adopt the resources that already exist (created by hand in the console) so
# the first apply updates them instead of failing or duplicating them.
# Delete this file once the first apply has succeeded.
#
# API Gateway routes/integrations/stage have generated IDs, so they are not
# listed here: run scripts/gen-api-imports.sh to create imports-api.tf.

import {
  to = aws_dynamodb_table.tracking
  id = "pnr-tracking"
}

import {
  to = aws_apigatewayv2_api.this
  id = "wqhly6ibz1"
}

import {
  for_each = local.lambdas
  to       = aws_lambda_function.this[each.key]
  id       = each.value.name
}

# The list function's log group does not exist yet (never logged anything), so it is
# created by Terraform instead of imported.
import {
  for_each = { for k, v in local.lambdas : k => v if k != "list" }
  to       = aws_cloudwatch_log_group.lambda[each.key]
  id       = "/aws/lambda/${each.value.name}"
}

import {
  to = aws_scheduler_schedule.update
  id = "default/pnr-tracker-update-schedule"
}
