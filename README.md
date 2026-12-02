# Trusted Publishing: tamper-evident timestamps for prediction files

This proof of concept records that a prediction file existed unchanged before a
given time, without sending its content outside the repository. Only a SHA-256
fingerprint is sent to the timestamp and signing services.

## Workflow

```mermaid
flowchart LR
    P[Plaier uploads to plaier-inbox] --> Q[Scheduled ingest]
    Q --> C[GitHub Actions timestamp workflow]
    A[FOKUS adds prediction file] --> B[Push to main]
    B --> C
    C --> D[Calculate SHA-256 fingerprint]
    D --> E[FreeTSA creates RFC 3161 timestamp]
    D --> F[Sigstore signs the prediction]
    F --> G[Rekor records the signing event]
    E --> H[timestamp-bot commits proofs]
    G --> H
    H --> I[Proofs available under proofs/]
```

## Basic Idea

1. FreeTSA path: GitHub Actions calculates a SHA-256 fingerprint of the prediction file and sends that fingerprint to
   FreeTSA in an RFC 3161 timestamp request. FreeTSA returns a signed timestamp response, which is saved as the .tsr
   file in proofs/ (along with the request .tsq and recorded digest .sha256).
2. Sigstore/Rekor path:
    * GitHub Actions uses Sigstore to sign the prediction file with its temporary workflow identity.
      Sigstore calculates the file digest as part of that signing, and Rekor publicly records the signing event,
      including
      the digest, signature, and workflow certificate metadata. The local .sigstore.json file in proofs/ contains the
      signature bundle and Rekor evidence needed to verify it later.
    * The Sigstore workflow proves that the repository’s GitHub Actions timestamp.yml workflow signed the exact
      prediction file, and that Rekor recorded this signing event at a specific time.

## Submit a prediction

Plaier uploads to the private repository `anpfiff-fokus/plaier-inbox`, not to
this one:

1. Add the file as `predictions/team/YYMMDD_team_scores.csv` or
   `predictions/player/YYMMDD_player_scores.csv` in `plaier-inbox`, with
   enough lead time before the deadline. The proof time is the time of
   stamping, not of the upload.
2. On Fridays every 10 minutes, and once a day otherwise, the **Timestamp
   predictions** workflow copies new valid files into `predictions/`, stamps
   them, and commits predictions and proofs in one bot commit. Exact times:
   [ingest schedule](docs/repository-setup.md#ingest-schedule). Changed or invalid files are rejected and the run turns
   red. Files deleted from the inbox stay here.

FOKUS can also push a prediction directly to `main`; the workflow then stamps
it in the same way.

Once proofs exist, never edit, delete, or rename the prediction. Submit a
correction as a new file instead.

## Run for one file

Use this when a particular prediction needs to be stamped or a prior run failed.
Leave the input empty to run an ingest from `plaier-inbox` immediately.

1. Open **Actions** and select **Timestamp predictions**.
2. Set the branch selector to `main`.
3. Select **Run workflow** and enter the full path, including `predictions/`:
   `predictions/team/261127_team_scores.csv`.
4. Wait for the workflow to finish and create its proof commit.

## Verify a prediction

```sh
scripts/verify.sh predictions/team/261127_team_scores.csv
```

Successful verification ends with `RESULT: PASS`. Install
[`cosign`](https://github.com/sigstore/cosign) (`brew install cosign`) to verify
the Sigstore/Rekor proof as well.

## Further documentation

- [Concept and limitations](docs/concept.md)
- [Technical workflow reference](docs/workflow-process.md)
- [Frequently asked questions](docs/faq.md)
- [Repository settings and access](docs/repository-setup.md)
