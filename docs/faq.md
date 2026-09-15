# Frequently asked questions

## Proof chain

### What is a file digest?

A file digest is a short, fixed-length fingerprint calculated from a file's exact
contents. This repository uses the SHA-256 algorithm.

For example, the workflow calculates a digest for:

```text
predictions/2026-27/spieltag-02.json
```

If any byte changes, including a prediction value, whitespace, or line ending,
the SHA-256 digest changes too. The workflow stores the digest in:

```text
proofs/2026-27/spieltag-02.json.sha256
```

FreeTSA timestamps this digest, and Sigstore uses the digest while
signing it. Later, verification calculates a new digest from the supplied file
and compares it with the recorded proof. Matching digests mean the file is
unchanged; different digests mean it has changed.

A digest does not reveal the full file content, but it can confirm guessed
content: someone can calculate the digest of a possible file and compare it with
the recorded digest.

### What exactly do Sigstore and Rekor do in the proof chain?

FreeTSA proves that a file's fingerprint existed at a particular time. Sigstore
and Rekor add a separate public record of who created the proof: they show that
this repository's GitHub Actions workflow signed that exact prediction file.

This gives verifiers two independent checks. FreeTSA provides the timestamp;
Sigstore and Rekor provide public workflow provenance and make the signing event
independently inspectable. Sigstore creates the signature, while Rekor records
the signing event in its public append-only log. The generated
`.sigstore.json` bundle contains the signature, workflow identity, and signed
file digest needed to check that record later.

Sigstore and Rekor do not receive or store the raw prediction content. They also
do not store the FreeTSA timestamp response. The FreeTSA proof is a separate
RFC 3161 artifact kept in `proofs/<season>/<file>.json.tsr`.

The public Sigstore/Rekor record includes the file digest and signing/provenance
metadata, such as the workflow identity and log time. A person who can guess a
possible prediction file can calculate its digest and compare it with the public
record; the digest does not by itself reveal the prediction content.

### Are the FreeTSA and Sigstore/Rekor proofs connected?

They are independent proofs of the same prediction file. FreeTSA does not send
anything to Sigstore or Rekor, and Sigstore/Rekor do not receive the FreeTSA
timestamp response.

The connection is the prediction file itself. The workflow gives FreeTSA a
fingerprint calculated from that file, and Sigstore signs the same file. Later,
a verifier checks both proofs against the same file. If the file has changed,
both checks fail because neither proof matches its new content.

The two proof files are stored together under the same base name, for example:

```text
proofs/2026-27/spieltag-02.json.tsr
proofs/2026-27/spieltag-02.json.sigstore.json
```

This matching filename is a repository convention, not a cryptographic link
between the two external services. Keeping the proofs independent is useful:
each service provides a separate source of evidence for the same file.

### What is the FreeTSA certificate chain and what is it used for?

In simple terms, the certificate chain is the trusted ID card used to check that
the timestamp response was genuinely signed by FreeTSA, rather than by someone
pretending to be FreeTSA.

In this repository, `tsa/freetsa/tsa.crt` is FreeTSA's timestamp-signing
certificate, and `tsa/freetsa/cacert.pem` is the certificate authority that
supports trusting it. `stamp.sh` and `scripts/verify.sh` use them to validate
the signature inside the RFC 3161 response.

This is slightly different from verifying the website connection itself. `curl`
uses HTTPS to connect to FreeTSA; the stored certificate chain verifies the
signed timestamp response afterwards. Keeping the certificates in the repository
means this later proof check does not need to download them from FreeTSA.

## Sigstore signing

### What exactly is Sigstore?

Sigstore is a service that lets GitHub Actions put a verifiable digital seal on
a file. The seal proves that the file has not changed since it was signed and
identifies the workflow that created it.

It avoids the need for this repository to store and protect a permanent secret
signing key. Instead, GitHub Actions receives a temporary identity for the run,
which Sigstore uses to create the seal.

For this repository, Sigstore connects the signature to the GitHub Actions OIDC
identity for the `timestamp.yml` workflow. When `cosign` is installed, local
verification checks that the signature matches the prediction file and was
issued by the expected workflow identity. Without `cosign`, the verifier skips
the Sigstore/Rekor check.

### What is a keyless Sigstore signature?

A digital signature proves that a particular identity signed particular file
content. Traditional signing uses a private key that a person or service keeps
for a long time. A keyless Sigstore signature instead uses a temporary signing
certificate issued for one identity and one short period.

Here, the GitHub Actions workflow uses `cosign sign-blob` to sign the prediction
file. Sigstore records the resulting signature and certificate information in
the `.sigstore.json` bundle and Rekor entry. A verifier with `cosign` can check
that the signature matches the file and that it came from the expected GitHub
Actions workflow, without this repository having to manage a permanent private
key.

### What is a short-lived OIDC identity?

OIDC, short for OpenID Connect, is a standard for issuing signed identity tokens.
GitHub Actions can request a short-lived OIDC token while a workflow is running.
The token states which GitHub repository and workflow requested it, among other
workflow context.

For this repository, Sigstore uses that token to issue the temporary certificate
for the keyless signature. It expires shortly after issuance, so it cannot be
reused as a long-term signing credential. During verification, `cosign` checks
that the signing certificate was issued by GitHub's OIDC provider and matches
the expected `timestamp.yml` workflow identity.

## Rekor public record

### What exactly is Rekor?

Rekor is Sigstore's public transparency log. Once a signing event is entered,
the log is designed to be append-only: entries can be added, but existing
entries are not silently changed or removed.

Rekor adds an independently inspectable record of when the Sigstore signing
event was logged. It is not a qualified legal timestamp service. In this
repository, its time and workflow provenance complement the separate FreeTSA
RFC 3161 timestamp.

### What is a Rekor transparency-log entry?

A Rekor transparency-log entry is the public record created when Sigstore logs a
signature. It includes the signed file digest, signature and certificate data,
and the log's integration time. Rekor signs the log-entry evidence so a verifier
can check that the entry was accepted by the log.

The `.sigstore.json` bundle saved by this workflow includes the information
needed by `cosign` to verify that evidence. This makes the signature event
publicly auditable: a verifier can check both that the file matches the
signature and that Rekor recorded the signing event.

### Where can I access the public Sigstore/Rekor record?

The public Rekor search interface is available at
[search.sigstore.dev](https://search.sigstore.dev/). The public Rekor service
and API are available at [rekor.sigstore.dev](https://rekor.sigstore.dev/).

Each prediction's local proof bundle at
`proofs/<season>/<file>.json.sigstore.json` contains its Rekor log metadata,
including the log ID, log index, and Rekor integration time. For example:

```sh
jq '.rekorBundle.Payload | {logID, logIndex, integratedTime}' \
  proofs/2026-27/spieltag-02.json.sigstore.json
```

The recommended way to check the exact record is to verify the saved bundle,
rather than relying on a web search result:

```sh
cosign verify-blob --bundle proofs/2026-27/spieltag-02.json.sigstore.json \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github.com/anpfiff-fokus/plaier-trusted-publishing/\.github/workflows/timestamp\.yml@' \
  predictions/2026-27/spieltag-02.json
```

This checks that the prediction matches its signature and that the bundle's
Rekor evidence is valid for the expected GitHub Actions workflow. It requires
[`cosign`](https://github.com/sigstore/cosign); install it on macOS with
`brew install cosign`.

## Integrity and recovery

### What happens if someone deletes a proof file?

Proof files must not be edited or deleted by hand. Only the timestamp workflow
is allowed to write `proofs/`.

The current workflow considers a prediction already stamped when both its
`.tsr` and `.sigstore.json` files exist. The outcome of deleting a proof
therefore depends on which file is missing:

| Deleted artifact           | Result on a later timestamp run                                                                                                                                                                                                                                      |
|----------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `.tsr` or `.sigstore.json` | The prediction is treated as unstamped. A later qualifying push or manual run can generate a complete new proof set for the current file content.                                                                                                                    |
| `.sha256` or `.tsq` only   | The prediction is still considered stamped. The workflow does not regenerate the missing file automatically. Missing `.sha256` makes `scripts/verify.sh` fail its digest check; missing `.tsq` does not prevent the verifier's digest, FreeTSA, and Sigstore checks. |

Removing a `.tsr` or `.sigstore.json` does not restore the original proof. It
creates a new timestamp and signature if the workflow is run again. Do not
manually restore, create, or commit proof files; report the deletion to a
repository maintainer instead.

### What happens if someone deletes a prediction and re-adds it changed under the same name?

This is forbidden. A prediction file must never be deleted, changed, or renamed
after its proofs exist.

If the original `.tsr` and `.sigstore.json` proofs still exist, the current
workflow sees the re-added file as already stamped because it uses the same
path. It does not create replacement proofs. The old proofs bind to the old
bytes, so local verification of the changed file fails.

For example, changing a proven file and running:

```sh
scripts/verify.sh predictions/2026-27/spieltag-02.json
```

produces output similar to the following when `cosign` is installed:

```text
FAIL  sha256 mismatch (recorded: ..., actual: ...)
FAIL  RFC 3161 token invalid or does not match file
FAIL  Sigstore verification failed

RESULT: FAIL
```

Without `cosign`, the same check reports `SKIP  cosign not installed, Sigstore
bundle not checked`; it still fails overall because the digest and FreeTSA checks
do not match the changed file.

If the re-added file has exactly the same bytes as before, its existing proofs
can verify again. That does not establish a new submission time.

### What happens if someone re-adds a changed prediction under a different name?

A different name maps to a different path under `proofs/`, so it has no
existing proofs. A later qualifying push or manual dispatch creates a new proof
set for the new file and its current content.

For example, a correction can be submitted as:

```text
predictions/2026-27/spieltag-02-correction.json
```

Its proofs are stored separately:

```text
proofs/2026-27/spieltag-02-correction.json.sha256
proofs/2026-27/spieltag-02-correction.json.tsq
proofs/2026-27/spieltag-02-correction.json.tsr
proofs/2026-27/spieltag-02-correction.json.sigstore.json
```

The original prediction and its original proofs should remain untouched. The
new proof demonstrates when the correction's content was timestamped; it does
not replace or alter the original proof.
