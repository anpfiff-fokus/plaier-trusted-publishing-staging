# Repository settings and access

## Access

| Repository | FOKUS | Plaier |
|---|---|---|
| `anpfiff-fokus/plaier-trusted-publishing` (private) | Admin or write | No access |
| `anpfiff-fokus/plaier-inbox` (private) | Admin | Write |

Plaier never gets write access to this repository. With write access, a
submitter could change the workflow or delete predictions after the fact. The
inbox keeps submission separate from proof publication.

## Secrets and variables

Set under **Settings → Secrets and variables → Actions** of this repository.

| Name | Kind | Purpose |
|---|---|---|
| `INBOX_TOKEN` | Secret | Read access to `plaier-inbox` for the scheduled ingest. Required. |
| `TSA_NAME` | Variable | Directory under `tsa/` with `cacert.pem` and `tsa.crt`. Default: `freetsa`. |
| `TSA_URL` | Variable | RFC 3161 endpoint. Default: `https://freetsa.org/tsr`. |
| `TSA_AUTH` | Secret | `user:password` for TSAs with HTTP basic auth, such as DGN. |
| `TSA_CLIENT_CERT`, `TSA_CLIENT_KEY` | Secrets | PEM client certificate and key for TSAs with mTLS, such as D-Trust. |

### `INBOX_TOKEN`

Create a fine-grained personal access token:

- Resource owner: `anpfiff-fokus`.
- Repository access: only `anpfiff-fokus/plaier-inbox`.
- Permissions: **Contents: Read-only** (Metadata: Read-only is added
  automatically). No other permissions.
- Expiration: set a date and note it.

Store it as the secret `INBOX_TOKEN`. Before it expires, create a new token and
replace the secret. With a missing or expired token, every scheduled run fails
at the **Check out plaier-inbox** step and no new predictions are ingested.

## GitHub Actions

- The workflow requests its own permissions (`id-token: write` for Sigstore,
  `contents: write` for the bot commit).
- Scheduled runs use the workflow on `main`. GitHub may start them late under
  load. See the ingest schedule below.
- GitHub sends failure notifications for scheduled runs to the user who last
  changed the `cron` schedule.

## Ingest schedule

Plaier normally delivers on Fridays. The workflow checks `plaier-inbox` at these
times (cron in UTC, set in `.github/workflows/timestamp.yml`):

| When (UTC) | cron | German time |
|---|---|---|
| Fridays, every 10 minutes from 00:03 to 23:53 | `3-59/10 * * * 5` | Fri 01:03 to Sat 00:53 (CET), Fri 02:03 to Sat 01:53 (CEST) |
| Every day at 06:17 | `17 6 * * *` | 07:17 (CET), 08:17 (CEST) |

A file uploaded on a Friday is stamped within about 10 minutes; on other days,
by the next morning. For an urgent upload outside Friday, start **Timestamp
predictions** manually with an empty `prediction_file` input.

### Why not more often

On a private repository, each run uses at least one billed minute, because
GitHub rounds every job up to a whole minute. GitHub Free includes 12 USD of
Actions compute per month, about 2,000 minutes on a standard Linux runner.
Without a payment method, Actions usage is blocked once this is used up, which
would also stop the push-triggered stamping.

| Schedule | Runs per month | Share of GitHub Free |
|---|---|---|
| Every 10 minutes, daily | about 4,380 | about 220 %: blocked mid-month |
| **Fridays every 10 minutes, plus daily once (current)** | **about 660** | **about 33 %** |

Sources (checked 2026-12-02): GitHub Docs, "GitHub Actions billing" and
"Actions runner pricing". Check usage under **Settings → Billing and
licensing** of the account `anpfiff-fokus`. If the schedule changes, update
this section and the comment in `timestamp.yml`.

## Protection for `main`

Where the plan allows rulesets, block force pushes and branch deletion on
`main`. Do not require pull requests: `timestamp-bot` pushes proof commits
directly to `main`.
