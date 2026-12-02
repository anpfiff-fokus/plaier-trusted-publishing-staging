#!/usr/bin/env bash
# Independently verify that a prediction file existed unchanged at the recorded times.
# Needs only: openssl, cosign, shasum. No access to Fraunhofer systems required.
#
# Usage: scripts/verify.sh predictions/<season>/<file>.json [proofs-dir]
#   proofs-dir defaults to proofs/<season>/
set -uo pipefail

file="${1:?usage: verify.sh <prediction-file> [proofs-dir]}"
repo_root="$(cd "$(dirname "$0")/.." && pwd)"

proof_dir="${2:-proofs/$(dirname "${file#predictions/}")}"
base="$proof_dir/$(basename "$file")"

tsa_root="$repo_root/tsa"   # one subdirectory per TSA: cacert.pem + tsa.crt
# Identity of the GitHub Actions workflow allowed to have produced the signature:
# timestamp.yml running on main only, not on other branches.
repo="${GITHUB_REPOSITORY:-anpfiff-fokus/plaier-trusted-publishing}"
identity_re="^https://github.com/${repo}/\.github/workflows/timestamp\.yml@refs/heads/main$"
issuer="https://token.actions.githubusercontent.com"

fail=0
ok()   { echo "PASS  $*"; }
bad()  { echo "FAIL  $*"; fail=1; }

echo "file:   $file"
echo "proofs: $base.*"
echo

# 1. Digest
want="$(cut -d' ' -f1 "$base.sha256" 2>/dev/null)"
have="$(shasum -a 256 "$file" | cut -d' ' -f1)"
if [[ -n "$want" && "$want" == "$have" ]]; then ok "sha256 matches recorded digest"; else bad "sha256 mismatch (recorded: ${want:-none}, actual: $have)"; fi

# 2. RFC 3161 token binds digest + time, signed by one of the vendored TSAs
tsa_name=""
for d in "$tsa_root"/*/; do
  if openssl ts -verify -data "$file" -in "$base.tsr" -CAfile "$d/cacert.pem" -untrusted "$d/tsa.crt" >/dev/null 2>&1; then
    tsa_name="$(basename "$d")"; break
  fi
done
if [[ -n "$tsa_name" ]]; then
  ts="$(openssl ts -reply -in "$base.tsr" -text 2>/dev/null | sed -n 's/^Time stamp: //p')"
  ok "RFC 3161 token valid, TSA: $tsa_name, time: $ts"
else
  bad "RFC 3161 token invalid, does not match file, or signed by unknown TSA"
fi

# 3. Sigstore: signature by the CI workflow identity, logged in public Rekor
if command -v cosign >/dev/null; then
  if cosign verify-blob --bundle "$base.sigstore.json" \
       --certificate-oidc-issuer "$issuer" \
       --certificate-identity-regexp "$identity_re" \
       "$file" >/dev/null 2>&1; then
    # integratedTime is a unix epoch; cosign v3 bundles quote it, v2 bundles do not.
    epoch="$(grep -oE '"integratedTime": *"?[0-9]+' "$base.sigstore.json" | grep -oE '[0-9]+$' | head -1)"
    iso="$(date -u -d "@$epoch" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$epoch" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "epoch $epoch")"
    ok "Sigstore bundle valid, signed by $repo workflow, Rekor time: $iso"
  else
    bad "Sigstore verification failed"
  fi
else
  echo "SKIP  cosign not installed, Sigstore bundle not checked"
fi

echo
if [[ $fail -eq 0 ]]; then echo "RESULT: PASS"; else echo "RESULT: FAIL"; fi
exit $fail
