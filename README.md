# Trusted Publishing: tamper-evident timestamps for prediction files

This proof of concept records that a prediction file existed unchanged before a
given time, without sending its content outside the repository. Only a SHA-256
fingerprint is sent to the timestamp and signing services.

## Workflow

```mermaid
flowchart LR
    A[Submitter adds prediction JSON] --> B[Push to main]
    B --> C[GitHub Actions timestamp workflow]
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

1. Add one JSON file at `predictions/<season>/<name>.json`.
2. Push it to `main` before the relevant deadline.
3. The **Timestamp predictions** GitHub Actions workflow creates the timestamp
   and signing proofs, then adds them under `proofs/<season>/` in a bot commit.
4. Confirm the workflow is green. A red run means the prediction has no complete
   proof; fix the cause and push again.
5. Once proofs exist, never edit, delete, or rename the prediction. Submit a
   correction as a new file instead.

## Run for one file

Use this when a particular prediction needs to be stamped or a prior run failed:

1. Open **Actions** and select **Timestamp predictions**.
2. Set the branch selector to `main`.
3. Select **Run workflow** and enter the full path, including `predictions/`:
   `predictions/2026-27/spieltag-02.json`.
4. Wait for the workflow to finish and create its proof commit.

## Verify a prediction

```sh
scripts/verify.sh predictions/2026-27/spieltag-01.json
```

Successful verification ends with `RESULT: PASS`. Install
[`cosign`](https://github.com/sigstore/cosign) (`brew install cosign`) to verify
the Sigstore/Rekor proof as well.

## Further documentation

- [Concept and limitations](docs/concept.md)
- [Technical workflow reference](docs/workflow-process.md)
- [Frequently asked questions](docs/faq.md)
- [Repository settings, access, and release procedure](docs/repository-setup.md)
