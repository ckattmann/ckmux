#!/usr/bin/env bash
# Run SwiftPM package tests in parallel. Usage: test-packages.sh [package-name ...]
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JOBS="${CMUX_TEST_JOBS:-4}"
LOGS="$(mktemp -d -t ckmux-tests)"

run_package() {
  local dir="$1" logs="$2" name log started summary
  name="$(basename "$dir")"
  log="$logs/$name.log"
  started=$(date +%s)
  (cd "$dir" && swift test >"$log" 2>&1)
  # swift test exits non-zero on the GhosttyKit binary-name diagnostic, so judge by the summary.
  summary="$(grep -E 'Test run with [0-9]+ tests' "$log" | tail -1)"
  if [[ "$summary" == *" passed "* ]] && ! grep -qE 'with [1-9][0-9]* failures' "$log"; then
    printf 'PASS %-32s %4ss  %s\n' "$name" "$(( $(date +%s) - started ))" "${summary#*Test run with }"
  else
    printf 'FAIL %-32s %4ss  %s\n' "$name" "$(( $(date +%s) - started ))" "$log"
  fi
}
export -f run_package

packages=()
for dir in "$ROOT"/Packages/macOS/* "$ROOT"/Packages/Shared/*; do
  [[ -d "$dir/Tests" ]] || continue
  if (( $# == 0 )) || [[ " $* " == *" $(basename "$dir") "* ]]; then packages+=("$dir"); fi
done
(( ${#packages[@]} )) || { echo "no matching packages" >&2; exit 2; }

results="$(printf '%s\n' "${packages[@]}" | xargs -P "$JOBS" -I{} bash -c 'run_package "$1" "$2"' _ {} "$LOGS" | sort)"
grep '^PASS' <<<"$results" || true
# Timing-sensitive suites can fail under parallel load; rerun failures alone before reporting them.
status=0
while read -r name; do
  [[ -n "$name" ]] || continue
  for dir in "${packages[@]}"; do
    [[ "$(basename "$dir")" == "$name" ]] || continue
    retry="$(run_package "$dir" "$LOGS")"
    echo "$retry (rerun alone)"
    [[ "$retry" == PASS* ]] || status=1
  done
done < <(awk '/^FAIL/ {print $2}' <<<"$results")
(( status == 0 )) || exit 1
rm -rf "$LOGS"
