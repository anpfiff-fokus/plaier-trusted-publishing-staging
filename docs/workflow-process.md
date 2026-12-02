# Technical workflow reference

This document explains what happens when the repository timestamps a prediction.
The pipeline is defined by `.github/workflows/timestamp.yml` and implemented by
`scripts/stamp.sh`.

## Roles

| Participant | Role |
|---|---|
| Plaier | Uploads prediction CSV files to `plaier-inbox` before the deadline. |
| FOKUS | Can push prediction files directly to `main`. |
| GitHub Actions | Runs the timestamp workflow on `main`. |
| FreeTSA | Independently signs a timestamp for the file's SHA-256 fingerprint. |
| Sigstore and Rekor | Create a keyless workflow signature and public transparency-log record. |
| `timestamp-bot` | Commits completed proof files back to `main`. |

The prediction content stays in the repository. FreeTSA and Sigstore receive a
cryptographic fingerprint of the content, not the content itself.

## Triggers

- A push to `main` that changes `predictions/**` scans every regular file below
  `predictions/` and stamps each file without complete proofs.
- A scheduled run (Fridays every 10 minutes, otherwise daily at 06:17 UTC; see
  [ingest schedule](repository-setup.md#ingest-schedule)) ingests new files
  from `plaier-inbox` (see below) and then stamps every file without complete
  proofs.
- A manual dispatch with a `prediction_file` input stamps only that file. The
  dispatch must use `main`; its input must be a tracked, non-symlink
  `predictions/*.json` or `predictions/*.csv` path without parent-directory
  components. A manual dispatch with an empty input runs an ingest like the
  scheduled run.
- Workflow runs are serialized to prevent proof commits from racing each other.

## Ingest from plaier-inbox

Plaier has write access to `anpfiff-fokus/plaier-inbox` only. The workflow
checks out that repository with the read-only secret `INBOX_TOKEN` and runs
`scripts/ingest.sh`, which reads the committed files under `predictions/` and
applies these rules:

| Rule | Result |
|---|---|
| Path is `predictions/team/YYMMDD_team_scores.csv` or `predictions/player/YYMMDD_player_scores.csv` with a valid date | Required |
| First line equals the expected CSV header (trailing CRs ignored) | Required |
| Regular file (git mode `100644`), 1 byte to 2 MB | Required |
| File is new here | Copied byte for byte, then stamped |
| File exists here with identical content | Skipped |
| File exists here with different content | Rejected, never overwritten |
| File was deleted from the inbox | Ignored, never deleted here |
| File outside `predictions/`, or `.gitkeep` | Ignored |

Valid files are copied even if another file is rejected. Any rejection turns
the run red after the proofs are committed. New predictions and their proofs
are committed together:

```text
ingest: 1 file(s) from plaier-inbox@<commit>, timestamp 1 file(s) at 2026-12-04T09:20:00Z
```

The inbox content is treated as untrusted data: it is never executed, and a
path is only used after it matched the allowed pattern. The rules in
`scripts/ingest.sh` are kept in sync with `scripts/check.sh` in
`plaier-inbox`, which gives Plaier early feedback but is not authoritative.

## Example: from prediction to proof

This example follows a new file named
`predictions/2026-27/spieltag-02.json`.

### Before submission

The submitter adds a prediction file, but no proof files exist yet:

```text
predictions/2026-27/spieltag-02.json
```

They push it to the `main` branch. This starts the **Timestamp predictions**
workflow because the push changed a path under `predictions/`.

### 1. The workflow checks out `main`

GitHub Actions checks out the current `main` branch and installs `cosign`, which
is needed for the Sigstore signature.

For a push, the workflow searches all regular files below `predictions/`. An
earlier prediction without complete proofs can therefore also be stamped by the
same run. A file with both a `.tsr` and `.sigstore.json` proof is skipped.

### 2. A fingerprint is calculated

For `spieltag-02.json`, `stamp.sh` calculates a SHA-256 digest. Its format is:

```text
<64-character digest>  predictions/2026-27/spieltag-02.json
```

The digest depends on every byte in the file. Changing a team name, probability,
space, or line ending produces a different digest.

### 3. FreeTSA timestamps the fingerprint

The script creates an RFC 3161 timestamp request from the prediction file and
sends it to FreeTSA. FreeTSA returns a signed response containing the digest and
its timestamp.

Before continuing, the workflow verifies that response against the vendored
FreeTSA certificate chain in `tsa/freetsa/`. If the response is invalid or does
not match the prediction, the run stops and creates no proof files.

### 4. Sigstore signs the prediction

GitHub Actions uses its short-lived OIDC identity to create a keyless Sigstore
signature for the prediction file. Sigstore includes a Rekor transparency-log
entry in the resulting bundle. This records that the repository's timestamp
workflow performed the signing.

### 5. Proof files are written

Only after the digest, FreeTSA validation, and Sigstore signing all succeed does
the script move the four proof files from a temporary directory into `proofs/`.

## Proof artifacts

For `predictions/2026-27/spieltag-02.json`, the workflow creates:

```text
proofs/2026-27/spieltag-02.json.sha256
proofs/2026-27/spieltag-02.json.tsq
proofs/2026-27/spieltag-02.json.tsr
proofs/2026-27/spieltag-02.json.sigstore.json
```

| Artifact | Purpose |
|---|---|
| `.sha256` | Recorded SHA-256 digest of the prediction file. |
| `.tsq` | RFC 3161 request sent to FreeTSA. |
| `.tsr` | FreeTSA-signed RFC 3161 response containing the digest and timestamp. |
| `.sigstore.json` | Keyless Sigstore bundle with a Rekor transparency-log entry. |

`.tsq` and `.tsr` are binary files. The workflow commits new proofs as
`timestamp-bot`.

### 6. The workflow checks that the prediction is still current

Before publishing its proof commit, the workflow compares each new `.sha256`
proof with the prediction committed with it. It then fetches the latest
`origin/main` and, if the prediction already exists there, compares the proof
with that content as well.

For example, if someone updates `spieltag-02.json` while the workflow is waiting
for FreeTSA, the calculated digest no longer matches the version now on `main`.
The workflow fails instead of adding a proof for the old version. A later
push-triggered run can stamp the current version.

### 7. `timestamp-bot` publishes the proofs

When every new proof still matches the current prediction, the workflow creates
a separate commit similar to:

```text
proofs: timestamp 1 file(s) at 2026-09-07T10:30:00Z
```

The commit adds only files below `proofs/`. A green workflow and this bot commit
mean the prediction has complete proofs.

## Manual dispatch example

Use a manual run to retry a particular file after a failed run, or to stamp one
tracked prediction instead of scanning every unstamped file.

1. Open the repository's **Actions** tab and select **Timestamp predictions**.
2. Set the branch selector to `main`.
3. Select **Run workflow**.
4. Enter the full repository-relative path, including `predictions/`:

```text
predictions/2026-27/spieltag-02.json
```

5. Start the workflow. It performs the preceding timestamping steps for this
   file only.

The workflow accepts this input because it is a tracked, regular JSON or CSV file under
`predictions/`. Selecting a file that already has complete proofs is safe: the
script reports it as already stamped and the workflow creates no bot commit.

## When validation fails

### Manual-input validation failure

Manual dispatch validates the input before `stamp.sh` runs. These values are
rejected:

| Input | Why it fails |
|---|---|
| `spieltag-02.json` | The required `predictions/` prefix is missing. |
| `2026-27/spieltag-02.json` | The path is not repository-relative from `predictions/`. |
| `predictions/2026-27/../spieltag-02.json` | Parent-directory components are not allowed. |
| `predictions/2026-27/spieltag-02.txt` | Only JSON and CSV files are accepted. |
| A path not tracked on `main` | The workflow only timestamps submitted repository files. |

For example, entering `spieltag-02.json` produces this workflow error before any
external service is contacted:

```text
file must be a JSON or CSV file under predictions/
```

Select `main` in the Actions branch selector as well. Starting the manual run
from another branch fails with:

```text
manual runs must be started from the main branch
```

### Proof verification failure after a file changes

Suppose a prediction was successfully stamped, then someone changes a value:

```diff
- { "home": "FC Bayern München", "away": "Borussia Dortmund", "p_home": 0.52 }
+ { "home": "FC Bayern München", "away": "Borussia Dortmund", "p_home": 0.53 }
```

The existing proofs contain the fingerprint for the `0.52` version. Checking the
changed file locally produces output similar to:

```text
FAIL  sha256 mismatch (recorded: ..., actual: ...)
FAIL  RFC 3161 token invalid or does not match file
FAIL  Sigstore verification failed

RESULT: FAIL
```

This is intentional: the proofs show that the original bytes existed, not the
modified file. Do not modify the old file again. Submit the correction under a
new name, such as `predictions/2026-27/spieltag-02-correction.json`.

### Timestamping failure

FreeTSA must be reachable and its response must validate. Sigstore also needs
GitHub OIDC and access to its services. If one of these steps fails, the script
does not move its temporary artifacts into `proofs/`, and the workflow finishes
red. Resolve the failure and push again or use manual dispatch for the specific
file.

## Stamping behavior

`stamp.sh` writes proofs only after all three layers succeed: digest generation,
FreeTSA response validation against the vendored certificate chain, and Sigstore
keyless signing. Temporary artifacts are discarded on failure.

A file is considered already stamped only when both its `.tsr` and
`.sigstore.json` files exist. Before the bot pushes new proofs, the workflow
checks each new digest against the committed prediction and, where it already
exists, the current `origin/main` content. It fails instead of publishing a
stale proof if that content changed while the run was in progress.

The workflow needs GitHub OIDC for Sigstore signing, `contents: write` to commit
proofs, and network access to FreeTSA. It uses the vendored FreeTSA certificates
in `tsa/freetsa/` for validation.

## Verify a completed prediction

Requirements: `openssl`, `shasum`, and optionally
[`cosign`](https://github.com/sigstore/cosign) (`brew install cosign`).

```sh
scripts/verify.sh predictions/2026-27/spieltag-02.json
```

The verifier checks the digest and RFC 3161 token using `shasum` and `openssl`.
When `cosign` is available, it also verifies the bundle's GitHub Actions OIDC
issuer, the `timestamp.yml` workflow identity on `refs/heads/main`, and the
Rekor entry. By default,
it expects the `anpfiff-fokus/plaier-trusted-publishing` repository identity; use
`GITHUB_REPOSITORY=owner/repo` only to verify a bundle from another repository.

For an unchanged file with all proofs and `cosign` installed, the command ends
with three `PASS` lines and:

```text
RESULT: PASS
```

Without `cosign`, the Sigstore check is reported as `SKIP`; the digest and
FreeTSA checks can still produce `RESULT: PASS`.

## Inspect proofs without the script

```sh
F=predictions/2026-27/spieltag-02.json
P=proofs/2026-27/spieltag-02.json

# Compare the recorded and calculated digests.
shasum -a 256 "$F"
cat "$P.sha256"

# Verify the RFC 3161 token and show its certified time.
openssl ts -verify -data "$F" -in "$P.tsr" \
  -CAfile tsa/freetsa/cacert.pem -untrusted tsa/freetsa/tsa.crt
openssl ts -reply -in "$P.tsr" -text | grep 'Time stamp'

# Verify the signature, workflow identity, and Rekor bundle.
cosign verify-blob --bundle "$P.sigstore.json" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github.com/anpfiff-fokus/plaier-trusted-publishing/\.github/workflows/timestamp\.yml@refs/heads/main$' \
  "$F"
```

The FreeTSA certificates are vendored in `tsa/freetsa/`. Their expected SHA-256
fingerprints, as published by FreeTSA, are:

```text
2151b61137ffa86bf664691ba67e7da0b19f98c758e3d228d5d8ebf27e044438  cacert.pem
8bfb0305bb64e2571ca507552ef3245cb1c2fee8728e0ff8689225081ea13467  tsa.crt
```
