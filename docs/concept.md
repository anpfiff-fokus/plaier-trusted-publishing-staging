# Trusted publishing concept

## Goal

This proof of concept demonstrates that a prediction file existed with exactly
the submitted content before a given deadline, while keeping the prediction
content confidential until it may be released.

The system is designed to provide more than an internal record: a third party
should later be able to check the file content and independently verify the
recorded times.

## What is recorded

The workflow calculates a SHA-256 fingerprint of each submitted prediction. The
prediction content remains in the repository; only this fingerprint is sent to
external services.

The workflow stores three complementary proof layers:

| Layer | Contribution |
|---|---|
| SHA-256 digest | Detects any later change to the prediction content. |
| FreeTSA RFC 3161 token | An independent service cryptographically attests to the digest at a time. |
| Sigstore/Rekor bundle | Shows that this repository's GitHub Actions workflow signed the file and recorded the event in a public transparency log. |

Git history provides submission context, but is not itself a trusted timestamp:
commit timestamps can be manipulated and repository administrators can rewrite
history. The independent timestamp and public Rekor record provide the external
anchors.

## Operating model

Plaier uploads a prediction to the private `plaier-inbox` repository before its
deadline. A scheduled workflow in this repository copies new valid files (on
Fridays every 10 minutes, otherwise once a day), never overwrites or deletes accepted files, and generates and
commits the proofs automatically. Plaier has no write access to this
repository, so it cannot change the workflow or remove submitted predictions.
FOKUS can also push predictions directly to `main`. A prediction must
remain unchanged after its proofs exist, because the proofs bind to its exact
bytes. Corrections are submitted as a new file.

After the season, a verifier can receive the prediction file and use the stored
proofs to verify both its integrity and its recorded timestamps. Proofs bind to
file content rather than commit IDs, so they remain valid if the private
prediction history is later removed before publication.

## Limitations

- FreeTSA is not an eIDAS-qualified trust service. A qualified service such as
  D-Trust (Bundesdruckerei group, contract and access certificate) or DGN
  (self-registration, cents per stamp) plugs in via the `TSA_*` settings described
  in `repository-setup.md`; only its certificate chain under `tsa/` is new.
- Rekor timestamps are operational timestamps from Sigstore infrastructure, not
  qualified legal timestamps. They provide public transparency and workflow
  provenance alongside the RFC 3161 token.
- The system proves the time of the timestamping process, not an earlier
  upload or handover time. Ingest from `plaier-inbox` adds a delay: about
  10 minutes on Fridays, up to a day otherwise, and GitHub may start scheduled
  runs late. Uploads need lead time before the deadline.
- OpenTimestamps or another blockchain anchor is not included in this proof of
  concept.
