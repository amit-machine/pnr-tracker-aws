# Terraform

Infrastructure as code for PNR Tracker (`ap-south-1`). Needs Terraform **>= 1.11**: state locking uses S3's native lock file (`use_lockfile = true`), so there is **no DynamoDB lock table**.

## What it manages

| File | Resources |
| ---- | --------- |
| `dynamodb.tf` | `pnr-tracking` table (on-demand, PITR, deletion protection) + `PnrEmailIndex` GSI |
| `lambda.tf` | 5 Lambda functions, one least-privilege IAM role each (`pnr-tracker-<function>`), CloudWatch log groups |
| `api.tf` | HTTP API, 4 routes + proxy integrations, `$default` stage, CORS, invoke permissions |
| `scheduler.tf` | EventBridge Scheduler `pnr-tracker-update-schedule` (every 30 min, Asia/Calcutta) + its role |
| `bootstrap/` | State bucket (versioned, encrypted, TLS-only) and the two GitHub Actions roles (plan = read-only, apply = scoped to `pnr-*` resources) |

**Not managed (on purpose):**
- **Lambda code.** `deploy-lambdas.yml` keeps deploying it; Terraform ignores code changes.
- **`RAILKIT_API_KEY`.** Terraform seeds `CHANGE_ME` and then ignores the value. Set the real key in the Lambda console. (Once imported, the live value is in the encrypted state file.)
- **SNS topics.** The app creates one per tracking request at runtime.
- **Amplify app / GitHub OIDC provider / existing `github-actions-pnr-deploy` role.** Still manual. Amplify is a good phase 2.
- **Old Lambda execution roles.** Terraform creates new `pnr-tracker-*` roles and switches the functions to them. Delete the old roles afterwards.

## First-time setup (already done for this account)

1. **Bootstrap** (admin credentials, once, from your machine):
   ```bash
   cd infra/terraform/bootstrap
   terraform init && terraform apply
   ```
   Keep the resulting `terraform.tfstate` (local state is intentional here).
2. **GitHub**: create an environment named `production` (Settings -> Environments) and add yourself as a required reviewer. Only that environment can assume the apply role.
3. **Adopt existing resources**: done. The first apply imported the live table, functions, log groups, API and schedule using temporary import blocks, which have since been removed.
4. **From now on**, change `.tf` files in a PR, read the plan comment, merge, and approve the `production` deployment (the plan runs again on merge; apply only runs if it shows changes).

## Notes

- The apply role can create roles named `pnr-tracker-*` with any policy, so treat approval of the `production` environment as the real control.
- Commit `.terraform.lock.hcl` after your first local `terraform init` (add other platforms with `terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=windows_amd64`).
- The API Gateway URL does not change as long as the import in step 3 is used; do not replace the API or you will have to update `VITE_API_BASE_URL` in Amplify.

## Health check

`.github/workflows/aws-health-check.yml` (Actions tab -> Run workflow, on `main`) reads the live account through the read-only `github-actions-pnr-health-check` role (ViewOnlyAccess + logs/metrics, no DynamoDB item reads): schedule state, function settings, invocation/error counts, log health counts for the update Lambda, table and API. The repo is public, so it prints counts and settings only, never log lines, environment variables, emails or PNRs. After adding the role to `bootstrap/`, run `terraform apply` there once.

## Public repo: nothing sensitive in CI output

The plan/apply steps pipe Terraform output through a redaction filter (keys, secrets, tokens, 10-digit PNRs) because plans print Lambda environment variables. Keep that filter if you edit the workflow.

## Secrets

- The Railkit API key is in **Secrets Manager** (`pnr-tracker/railkit-api-key`, see `secrets.tf`). Terraform creates the empty secret only. The value is set by hand and never appears in config, plans or state. Lambdas receive the secret's *name* (`RAILKIT_SECRET_ID`) and read the value at cold start.
- Set or rotate it: console -> Secrets Manager -> `pnr-tracker/railkit-api-key` -> Retrieve secret value -> Edit -> Plaintext -> paste the key only. Lambdas pick up a new value after their next cold start (or force one by touching the function's config).
- Rule for this repo (it is public): never put a secret in a `.tf` file, a variable or an environment variable that Terraform manages. Use a Secrets Manager secret and pass the Lambda its name.
