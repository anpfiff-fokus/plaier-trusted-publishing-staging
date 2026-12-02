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
- Scheduled runs use the workflow on `main` and run every 10 minutes. GitHub may
  start them late under load. At this interval there are about 4,300 runs per
  month; on a private repository, each run is billed as at least one minute.
  Check the included minutes of the account's plan.
- GitHub sends failure notifications for scheduled runs to the user who last
  changed the `cron` schedule.

## Protection for `main`

Where the plan allows rulesets, block force pushes and branch deletion on
`main`. Do not require pull requests: `timestamp-bot` pushes proof commits
directly to `main`.
