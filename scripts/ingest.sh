#!/usr/bin/env bash
# Copy new prediction files from a checkout of the plaier-inbox repository into
# predictions/ of this repository. Append-only: never overwrites or deletes.
#
# Usage: scripts/ingest.sh <inbox-dir> [target-dir]
#   inbox-dir   git checkout of plaier-inbox; only its committed HEAD tree is read
#   target-dir  repository root to copy into (default: this repository)
#
# Output: stdout lists each newly copied file, one per line.
#         stderr reports skipped and rejected files.
# Exit:   0 no file rejected, 1 at least one file rejected (valid files are
#         still copied), 2 usage or internal error.
#
# The inbox is untrusted input: files are read as git blobs, never executed,
# and a path is used only after it matched the allowed pattern.
#
# Validation rules: keep in sync with plaier-inbox/scripts/check.sh.
set -uo pipefail

usage() { echo "usage: ingest.sh <inbox-dir> [target-dir]" >&2; exit 2; }
inbox="${1:-}"
[[ -n "$inbox" ]] || usage
target="${2:-$(cd "$(dirname "$0")/.." && pwd)}"
[[ -d "$target" ]] || { echo "target is not a directory: $target" >&2; exit 2; }
git -C "$inbox" rev-parse -q --verify 'HEAD^{tree}' >/dev/null 2>&1 \
  || { echo "not a git checkout with a commit: $inbox" >&2; exit 2; }

max_bytes=$((2 * 1024 * 1024))
team_header='tournament_id,tournament_name,team_id,team_name,team_nominal_score,team_effective_score'
player_header='tournament_id,tournament_name,team_id,team_name,player_id,player_name,player_score,player_minutes'
path_re='^predictions/(team|player)/([0-9]{2})([0-9]{2})([0-9]{2})_(team|player)_scores\.csv$'

rejected=0
reject() {
  # Paths come from the inbox: replace anything unusual so a file name cannot
  # start a new output line or inject a GitHub workflow command.
  local shown="${1//[^A-Za-z0-9._\/-]/?}"
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then echo "::error::rejected $shown: $2" >&2
  else echo "REJECT $shown: $2" >&2; fi
  rejected=1
}

# valid_date YY MM DD: calendar date in 2000-2099.
valid_date() {
  local y=$((2000 + 10#$1)) m=$((10#$2)) d=$((10#$3)) days
  (( m >= 1 && m <= 12 )) || return 1
  case $m in
    2) if (( (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 )); then days=29; else days=28; fi ;;
    4|6|9|11) days=30 ;;
    *) days=31 ;;
  esac
  (( d >= 1 && d <= days ))
}

listing="$(mktemp)"
trap 'rm -f "$listing"' EXIT
git -C "$inbox" ls-tree -r -z --full-tree HEAD -- predictions > "$listing" \
  || { echo "cannot list inbox tree: $inbox" >&2; exit 2; }

# Each entry: "<mode> <type> <object>\t<path>", NUL-terminated.
while IFS= read -r -d '' entry; do
  meta="${entry%%$'\t'*}"
  path="${entry#*$'\t'}"
  read -r mode type sha <<<"$meta"

  [[ "${path##*/}" == .gitkeep ]] && continue

  if [[ ! "$path" =~ $path_re ]]; then
    reject "$path" "path or file name not allowed"; continue
  fi
  kind="${BASH_REMATCH[1]}"
  if [[ "${BASH_REMATCH[5]}" != "$kind" ]]; then
    reject "$path" "file name does not match folder $kind"; continue
  fi
  if ! valid_date "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}"; then
    reject "$path" "invalid date in file name"; continue
  fi
  if [[ "$type" != blob || "$mode" != 100644 ]]; then
    reject "$path" "not a regular file (git mode $mode)"; continue
  fi

  size="$(git -C "$inbox" cat-file -s "$sha")" || { echo "cannot read $path" >&2; exit 2; }
  if (( size < 1 || size > max_bytes )); then
    reject "$path" "size $size bytes outside 1..$max_bytes"; continue
  fi

  header=""
  IFS= read -r header < <(git -C "$inbox" cat-file blob "$sha") || true
  # Plaier exports end lines with "\r\r\n": ignore trailing CRs here only;
  # the file itself is copied unchanged.
  while [[ "$header" == *$'\r' ]]; do header="${header%$'\r'}"; done
  if [[ "$kind" == team ]]; then want="$team_header"; else want="$player_header"; fi
  if [[ "$header" != "$want" ]]; then
    reject "$path" "unexpected header line for $kind file"; continue
  fi

  dest="$target/$path"
  if [[ -L "$dest" || ( -e "$dest" && ! -f "$dest" ) ]]; then
    reject "$path" "exists in target but is not a regular file"; continue
  fi
  if [[ -f "$dest" ]]; then
    if [[ "$(git hash-object --no-filters -- "$dest")" == "$sha" ]]; then
      echo "skip (already accepted) $path" >&2
    else
      reject "$path" "differs from the file already accepted; accepted files cannot be changed"
    fi
    continue
  fi

  mkdir -p "$(dirname "$dest")"
  tmp="$dest.ingest-tmp"
  if git -C "$inbox" cat-file blob "$sha" > "$tmp" && mv "$tmp" "$dest"; then
    echo "$path"
  else
    rm -f "$tmp"
    echo "copy failed: $path" >&2
    exit 2
  fi
done < "$listing"

exit "$rejected"
