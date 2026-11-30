# The Railkit API key. Terraform creates the empty secret only; the VALUE is set by
# hand (console or CLI) and is never in Terraform config, plans or state.
#
#   Secrets Manager -> pnr-tracker/railkit-api-key -> Retrieve secret value ->
#   Edit / Set secret value -> Plaintext -> paste the key only (no quotes, no JSON).
#
# Cost: about $0.40/month. Lambdas cache the value per container, so API calls are negligible.
resource "aws_secretsmanager_secret" "railkit" {
  name                    = "pnr-tracker/railkit-api-key"
  description             = "Railkit API key used by the PNR Lambdas. Value is set manually."
  recovery_window_in_days = 7
}
