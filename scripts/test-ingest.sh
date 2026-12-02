#!/usr/bin/env bash
# Tests for scripts/ingest.sh. Offline: builds throwaway git repositories as
# inbox fixtures and never calls stamp.sh.
#
# Usage: scripts/test-ingest.sh
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/ingest.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

team_header='tournament_id,tournament_name,team_id,team_name,team_nominal_score,team_effective_score'
player_header='tournament_id,tournament_name,team_id,team_name,player_id,player_name,player_score,player_minutes'
team_csv="$team_header"$'\n''8,Premier League,3,Arsenal,5571.2,5428.9'$'\n'
player_csv="$player_header"$'\n''8,Premier League,3,Arsenal,154561,David Raya,5905.4,1056'$'\n'

passed=0
failed=0
check() {
  local desc="$1"; shift
  if "$@"; then passed=$((passed + 1)); echo "ok    $desc"
  else failed=$((failed + 1)); echo "FAIL  $desc"; sed 's/^/      stderr: /' "$case_dir/err" 2>/dev/null; fi
}

# Start a fresh case with an empty inbox repository and an empty target.
new_case() {
  case_dir="$work/$1"; inbox="$case_dir/inbox"; target="$case_dir/target"
  mkdir -p "$inbox" "$target"
  git -C "$inbox" init -q
  # Store bytes as written, like plaier-inbox's ".gitattributes: predictions/** binary".
  git -C "$inbox" config core.autocrlf false
}
put()    { mkdir -p "$(dirname "$2/$3")"; printf '%s' "$4" > "$2/$3"; }   # put <label> <root> <path> <content>
inbox_put()  { put inbox "$inbox" "$1" "$2"; }
target_put() { put target "$target" "$1" "$2"; }
commit_inbox() {
  git -C "$inbox" add -A
  git -C "$inbox" -c user.name=test -c user.email=test@example.invalid commit -q -m test --allow-empty
}
run() { out="$("$script" "$inbox" "$target" 2>"$case_dir/err")"; rc=$?; }

same_bytes() { cmp -s "$inbox/$1" "$target/$1"; }
absent()     { [[ ! -e "$target/$1" && ! -L "$target/$1" ]]; }
target_is()  { [[ "$(cat "$target/$1"; echo .)" == "$2." ]]; }   # '.' keeps trailing newlines
rc_is()      { [[ "$rc" -eq "$1" ]]; }
out_is()     { [[ "$out" == "$1" ]]; }
err_has()    { grep -qF -- "$1" "$case_dir/err"; }

# 1. New valid files are copied byte for byte and listed on stdout.
new_case new
inbox_put predictions/team/261127_team_scores.csv "$team_csv"
inbox_put predictions/player/261127_player_scores.csv "$player_csv"
commit_inbox; run
check "new: exit 0" rc_is 0
check "new: team copied byte-identical" same_bytes predictions/team/261127_team_scores.csv
check "new: player copied byte-identical" same_bytes predictions/player/261127_player_scores.csv
check "new: stdout lists both files" out_is $'predictions/player/261127_player_scores.csv\npredictions/team/261127_team_scores.csv'

# 2. A file already accepted with identical content is skipped.
new_case identical
inbox_put predictions/team/261127_team_scores.csv "$team_csv"
target_put predictions/team/261127_team_scores.csv "$team_csv"
commit_inbox; run
check "identical: exit 0" rc_is 0
check "identical: stdout empty" out_is ""

# 3. A changed version of an accepted file is rejected and never overwrites it.
new_case changed
inbox_put predictions/team/261127_team_scores.csv "$team_csv"'9,Other,1,X,1,1'$'\n'
target_put predictions/team/261127_team_scores.csv "$team_csv"
commit_inbox; run
check "changed: exit 1" rc_is 1
check "changed: target unchanged" target_is predictions/team/261127_team_scores.csv "$team_csv"
check "changed: reason reported" err_has "differs from the file already accepted"

# 4. Invalid files are rejected and not copied.
reject_case() { # reject_case <name> <path> <expected reason>; inbox file prepared by caller
  commit_inbox; run
  check "$1: exit 1" rc_is 1
  check "$1: not copied" absent "$2"
  check "$1: reason reported" err_has "$3"
}
new_case wrong-folder;  inbox_put predictions/other/261127_team_scores.csv "$team_csv"
reject_case wrong-folder predictions/other/261127_team_scores.csv "path or file name not allowed"
new_case wrong-ext;     inbox_put predictions/team/261127_team_scores.json "$team_csv"
reject_case wrong-ext predictions/team/261127_team_scores.json "path or file name not allowed"
new_case kind-mismatch; inbox_put predictions/team/261127_player_scores.csv "$player_csv"
reject_case kind-mismatch predictions/team/261127_player_scores.csv "does not match folder"
new_case bad-date;      inbox_put predictions/team/260230_team_scores.csv "$team_csv"
reject_case bad-date predictions/team/260230_team_scores.csv "invalid date"
new_case no-leap;       inbox_put predictions/team/270229_team_scores.csv "$team_csv"
reject_case no-leap predictions/team/270229_team_scores.csv "invalid date"
new_case bad-header;    inbox_put predictions/team/261127_team_scores.csv "$player_csv"
reject_case bad-header predictions/team/261127_team_scores.csv "unexpected header"
new_case empty;         inbox_put predictions/team/261127_team_scores.csv ""
reject_case empty predictions/team/261127_team_scores.csv "size"
new_case too-big
inbox_put predictions/team/261127_team_scores.csv "$team_csv"
head -c 2200000 /dev/zero | tr '\0' 'x' >> "$inbox/predictions/team/261127_team_scores.csv"
reject_case too-big predictions/team/261127_team_scores.csv "size"
new_case symlink
inbox_put predictions/team/261127_team_scores.csv "$team_csv"
ln -s ../team/261127_team_scores.csv "$inbox/predictions/player/261127_player_scores.csv" 2>/dev/null \
  || { mkdir -p "$inbox/predictions/player"; ln -s ../team/261127_team_scores.csv "$inbox/predictions/player/261127_player_scores.csv"; }
reject_case symlink predictions/player/261127_player_scores.csv "not a regular file"
new_case executable
inbox_put predictions/team/261127_team_scores.csv "$team_csv"
chmod +x "$inbox/predictions/team/261127_team_scores.csv"
reject_case executable predictions/team/261127_team_scores.csv "not a regular file"

# 5. A leap day in a leap year is valid.
new_case leap
inbox_put predictions/team/280229_team_scores.csv "$team_csv"
commit_inbox; run
check "leap: exit 0" rc_is 0
check "leap: copied" same_bytes predictions/team/280229_team_scores.csv

# 5b. CRLF line endings (as Plaier exports them) are accepted and kept unchanged.
new_case crlf
inbox_put predictions/team/261127_team_scores.csv "$team_header"$'\r\n''8,Premier League,3,Arsenal,1,2'$'\r\n'
commit_inbox; run
check "crlf: exit 0" rc_is 0
check "crlf: copied byte-identical" same_bytes predictions/team/261127_team_scores.csv
# Current Plaier exports end lines with "\r\r\n".
new_case crcrlf
inbox_put predictions/player/261127_player_scores.csv "$player_header"$'\r\r\n''8,Premier League,3,Arsenal,1,X,2,3'$'\r\r\n'
commit_inbox; run
check "crcrlf: exit 0" rc_is 0
check "crcrlf: copied byte-identical" same_bytes predictions/player/261127_player_scores.csv

# 6. Files deleted from the inbox stay in the target.
new_case deleted
target_put predictions/team/261120_team_scores.csv "$team_csv"
inbox_put predictions/team/.gitkeep ""
commit_inbox; run
check "deleted: exit 0" rc_is 0
check "deleted: target file kept" target_is predictions/team/261120_team_scores.csv "$team_csv"

# 7. Valid files are copied even when another file is rejected.
new_case mixed
inbox_put predictions/team/261127_team_scores.csv "$team_csv"
inbox_put predictions/player/261127_player_scores.csv "$team_csv"
commit_inbox; run
check "mixed: exit 1" rc_is 1
check "mixed: valid file copied" same_bytes predictions/team/261127_team_scores.csv
check "mixed: invalid file not copied" absent predictions/player/261127_player_scores.csv
check "mixed: stdout lists only the valid file" out_is predictions/team/261127_team_scores.csv

# 8. Files outside predictions/ and .gitkeep files are ignored.
new_case ignored
inbox_put README.md "hello"
inbox_put scripts/check.sh "echo hi"
inbox_put predictions/team/.gitkeep ""
commit_inbox; run
check "ignored: exit 0" rc_is 0
check "ignored: stdout empty" out_is ""
check "ignored: README not copied" absent README.md

# 8b. Untrusted file names are printed on one line, without control characters.
new_case newline-name
inbox_put predictions/team/$'x\n::error::injected.csv' "$team_csv"
commit_inbox; run
check "newline-name: exit 1" rc_is 1
check "newline-name: no injected line" bash -c '! grep -q "^::error::injected" "$1"' _ "$case_dir/err"

# 9. Only committed content counts, not uncommitted files in the checkout.
new_case uncommitted
commit_inbox
inbox_put predictions/team/261127_team_scores.csv "$team_csv"
run
check "uncommitted: exit 0" rc_is 0
check "uncommitted: not copied" absent predictions/team/261127_team_scores.csv

# 10. Usage errors exit 2.
case_dir="$work/usage"; mkdir -p "$case_dir"
"$script" >/dev/null 2>"$case_dir/err"; rc=$?
check "usage: no argument exits 2" rc_is 2
"$script" "$work/does-not-exist" "$work" >/dev/null 2>"$case_dir/err"; rc=$?
check "usage: missing inbox exits 2" rc_is 2

echo
echo "passed: $passed, failed: $failed"
[[ $failed -eq 0 ]]
