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
