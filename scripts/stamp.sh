#!/usr/bin/env bash
# Create tamper-evident proofs for one prediction file:
#   <file>.sha256          digest
#   <file>.tsq / .tsr      RFC 3161 request + TSA response (FreeTSA by default)
#   <file>.sigstore.json   Sigstore keyless signature bundle (incl. Rekor entry)
#
# Usage: scripts/stamp.sh predictions/<season>/<file>.json
# Proofs land in proofs/<season>/. Idempotent: skips files already stamped.
#
# TSA selection (env):
#   TSA_NAME         directory under tsa/ holding cacert.pem + tsa.crt (default: freetsa)
#   TSA_URL          RFC 3161 endpoint (default: https://freetsa.org/tsr)
#   TSA_AUTH         "user:password" for HTTP basic auth (e.g. DGN)
#   TSA_CLIENT_CERT  PEM client certificate for mTLS (e.g. D-Trust), with TSA_CLIENT_KEY
set -euo pipefail

file="${1:?usage: stamp.sh <prediction-file>}"
[[ -f "$file" ]] || { echo "not a file: $file" >&2; exit 1; }
[[ "$file" == predictions/* ]] || { echo "file must live under predictions/: $file" >&2; exit 1; }

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

tsa_name="${TSA_NAME:-freetsa}"
tsa_url="${TSA_URL:-https://freetsa.org/tsr}"
tsa_ca="tsa/$tsa_name/cacert.pem"
tsa_cert="tsa/$tsa_name/tsa.crt"
[[ -f "$tsa_ca" && -f "$tsa_cert" ]] || { echo "missing TSA chain in tsa/$tsa_name/" >&2; exit 1; }

out_dir="proofs/${file#predictions/}"
out_dir="$(dirname "$out_dir")"
base="$out_dir/$(basename "$file")"
mkdir -p "$out_dir"

if [[ -f "$base.tsr" && -f "$base.sigstore.json" ]]; then
  echo "already stamped: $file"
  exit 0
fi

# Work in a temp dir; move proofs into place only when everything succeeded.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
t="$tmp/$(basename "$file")"

echo "== sha256"
shasum -a 256 "$file" | tee "$t.sha256"

echo "== RFC 3161 request -> $tsa_url"
openssl ts -query -data "$file" -sha256 -cert -no_nonce -out "$t.tsq"
curl --silent --show-error --fail \
  --retry 5 --retry-all-errors --retry-delay 5 --max-time 60 \
  ${TSA_AUTH:+-u "$TSA_AUTH"} \
  ${TSA_CLIENT_CERT:+--cert "$TSA_CLIENT_CERT" --key "${TSA_CLIENT_KEY:?TSA_CLIENT_KEY required with TSA_CLIENT_CERT}"} \
  -H 'Content-Type: application/timestamp-query' \
  --data-binary "@$t.tsq" "$tsa_url" -o "$t.tsr"

echo "== verify TSA response"
openssl ts -verify -data "$file" -in "$t.tsr" -CAfile "$tsa_ca" -untrusted "$tsa_cert"
openssl ts -reply -in "$t.tsr" -text | grep -E 'Time stamp:|Hash Algorithm|Message data' -A1

echo "== Sigstore keyless signature (Rekor)"
cosign sign-blob --yes --bundle "$t.sigstore.json" "$file"

mv "$t.sha256" "$t.tsq" "$t.tsr" "$t.sigstore.json" "$out_dir/"
echo "== proofs written to $out_dir/"
ls -1 "$base".*
