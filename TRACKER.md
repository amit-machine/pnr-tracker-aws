# Open issues tracker

Working list of known problems and follow-ups. Keep entries free of personal data
(no PNRs, emails or tracking IDs): this repo is public.

Status: `open` | `investigating` | `fixing` | `done`

Last reviewed: 2026-11-30 (read-only AWS check + full code/README review)

---

## Bugs

### BUG-1 Stale active tracking is never updated or stopped  `done` (deployed in #8)
**Seen:** one record is still `active=true` 12 days after its journey date, still
"Chart Not Prepared", and `updatedAt == createdAt` (never updated since creation).
The scheduler Lambda finds it on every 30-minute run and does nothing.

**Cause (code):** `backend/pnr-update-tracking/index.mjs`, in the per-record loop,
calls `isNotificationConfirmed()` first and does `continue` when it returns false
("Waiting for SNS confirmation"). That skips *everything* after it: the Railkit
fetch, the chart/confirmed/cancelled checks, and the `JOURNEY_OVER` check. A record
whose SNS subscription is never seen as confirmed therefore stays active forever and
is polled forever, even after the journey has passed.

**Fix implemented (branch, untested against live AWS):** unconfirmed records now close on `JOURNEY_OVER` or after 48h (`UNCONFIRMED`, silent, topic deleted); list Lambda and UI know the new reason. The existing stale record will close on the first run after deploy.

**Original fix ideas:**
- Run the cheap local checks (`isJourneyOver`, optionally an age limit) *before* the
  SNS confirmation gate so such records can always close.
- Add a timeout for unconfirmed subscriptions (SNS drops pending subscriptions after
  48h): stop with a new `stopReason` (e.g. `UNCONFIRMED`) and delete the topic.
- Decide what to do with the existing stale record (needs owner approval before any
  data change).

### BUG-2 `notificationStatus` is never updated  `done` (deployed in #8)
**Seen:** all 10 records have `notificationStatus = PENDING_CONFIRMATION`, including
ones the owner confirmed.

**Cause (code):** `pnr-track-request` writes `PENDING_CONFIRMATION` once at creation
(`index.mjs`, around the `PutCommand`). Nothing else in the repo ever writes the field.
`pnr-update-tracking` only reads SNS state via `isNotificationConfirmed()` and never
persists the result. `pnr-get-tracking` just returns the stored value.

**Fix implemented:** the update Lambda saves `CONFIRMED` when it sees a live subscription (`UNCONFIRMED` when closing unconfirmed). Old inactive records are not backfilled yet (DATA item, needs approval).

**Original fix ideas:**
- In `pnr-update-tracking`, when a subscription is seen confirmed, `UpdateItem`
  `notificationStatus = CONFIRMED` (and a `PENDING_CONFIRMATION`/`EXPIRED` state otherwise).
- Backfill existing records only after the owner approves.
- Show the real value in the UI, or drop the field if it stays unused.

### BUG-3 The active record's SNS topic has no subscription at all  `fixing` (resend path in PR, not deployed)
**Seen (read-only AWS check):** the topic for the active record exists but has 0
confirmed, 0 pending and 0 deleted subscriptions. The ARN stored in the record no longer exists.

**Evidence on the cause:** the update Lambda logged "Waiting for SNS confirmation" on
every one of the 96 runs in the 48 hours after creation (none ever saw a confirmed
subscription), while other trackings were confirmed and notified normally. So this
subscription was never seen confirmed, and SNS then purged it after 48h. A confirmation
that the Lambda could not see is not ruled out (the owner says it was confirmed), but
nothing in the logs, CloudTrail or code points to one. A missed or ignored email, or a mail
scanner or client consuming the link, remain possible but cannot be proven from AWS.

**Fix:** a repeat `POST /track` for an already-tracked PNR/email now re-subscribes, so SNS
sends the confirmation email again (only when `notificationStatus` is not `CONFIRMED`;
no IAM change, the role already has `sns:Subscribe`). The 409 message says so and the UI
text now mentions the 48 hour limit and how to get the email again.

**Follow-ups:** the Lambda still measures the 48h limit from `createdAt`, so a resend
late in the window does not extend it; a request that expires can simply be created again.

---

## Data inconsistencies (production table `pnr-tracking`)

### DATA-1 Active record lacks fields that other records have  `open`
It has no `invalidCheckCount`, `verified` or `stopReason`. Mostly harmless (code
defaults `invalidCheckCount` to 0) but worth normalising. Note `verified` is not read
or written by any code in the repo; find out where it came from or remove it.

### DATA-2 Two legacy records use the old schema  `open`
Two September records have no source, destination, quota, class or arrival date.
README says only active ones were backfilled. Decide: backfill, delete, or leave.

### DATA-3 Old finished records are kept forever  `open`
Nothing deletes or expires stopped records (a Scan is used for listing, so growth
costs more over time). Consider a DynamoDB TTL attribute.

### DATA-4 Stop reason versus passenger status looks odd in some records  `open`
Examples: `CHART_PREPARED` with a cancelled passenger; `CHART_PREPARED` with
all-waitlisted (RLWL) passengers. Probably correct (chart precedence), but confirm the
intended priority and that the final email wording matches it.

---

## Smaller code issues

### CODE-1 `RLWL` shown raw in emails  `open`
`statusLabel()` in `pnr-update-tracking` only recognises `WL*`, so `RLWL`, `PQWL`,
`GNWL` etc. print as raw codes. Also check `frontend/src/utils/pnrUtils.js` `statusLabel`.

### CODE-2 Journey-over compares departure time, not arrival  `open`
Tracking stops at departure. Intended per README, but note it for the UI text.

### CODE-3 Per-run console logging is very verbose  `open`
Every run logs full previous/current status JSON (contains PNR and passenger data)
to CloudWatch. Consider trimming, and set a log retention period.

---

## Operations and monitoring

### OPS-1 No alarm when the scheduler or Lambda misbehaves  `open`
README lists this as future work. Suggested: Lambda error alarm, "no invocation in 2h"
alarm, and a metric or log line for "records stuck waiting for confirmation".

### OPS-2 Lambda deploys code only  `open`
Settings, env vars and roles are managed by Terraform now (see `infra/terraform/`), but
README's deployment section still says they are changed manually. Update the README.

---

## Known gaps accepted for now (from README)

- No authentication on tracking routes (anyone with an email or PNR can list trackings).
- Filtered DynamoDB Scan instead of an email GSI.
- No rate limiting beyond API Gateway defaults.
- No automated tests (the update Lambda's diff and stop logic is a good first target).

---

## Suggested order

1. BUG-3 (find out why the subscription is gone)
2. BUG-1 (let records always close)
3. BUG-2 (persist real notification status)
4. DATA-1..4 cleanup (with owner approval, after the code fixes)
5. CODE / OPS items
