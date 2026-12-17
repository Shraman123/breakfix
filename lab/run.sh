#!/usr/bin/env bash
# Usage: sudo lab/run.sh <scenario>...   (or "all")
# For each scenario: healthy -> inject fault -> customer check fails -> blind triage -> fix -> healthy.
cd "$(dirname "$0")/.." || exit 1
export ROOT=$PWD
[ "$1" = all ] && set -- $(ls lab/scenarios | sed 's/\.sh$//')
mkdir -p out; fail=0

run_one() (
  source lab/lib.sh; source "lab/scenarios/$1.sh"
  export OUT=$ROOT/out/$1; rm -rf "$OUT"; mkdir -p "$OUT"
  trap 'cleanup >/dev/null 2>&1' EXIT
  t() { python3 -m triage "${TRIAGE[@]}" "$@"; }
  causes() { t --json | python3 -c 'import json,sys; print(",".join(sorted({f["code"] for f in json.load(sys.stdin) if f["level"]=="cause"})))'; }
  until_ok() { for _ in $(seq 45); do check >/dev/null 2>&1 && return 0; sleep 2; done; return 1; }
  # broken = the check fails three times in a row
  until_broken() { local n=0; for _ in $(seq 45); do if check >/dev/null 2>&1; then n=0; else n=$((n+1)); fi; [ $n -ge 3 ] && return 0; sleep 1; done; return 1; }
  report() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" > "$OUT/result.tsv"; printf '%-28s %-6s triage=%s %s\n' "$1" "$2" "$3" "$4"; }

  setup > "$OUT/setup.log" 2>&1
  until_ok || { report "$1" FAIL - "never healthy after setup"; check; tail -30 "$OUT/setup.log"; exit 1; }
  before=$(causes)
  break_it > "$OUT/break.log" 2>&1
  until_broken || { report "$1" FAIL - "fault had no effect"; tail "$OUT/break.log"; exit 1; }
  { echo '$ customer check'; check 2>&1; echo "exit $?"; } > "$OUT/symptom.txt"
  start=$(date +%s.%N)
  t > "$OUT/triage.txt"
  took=$(python3 -c "import time;print(round(time.time()-$start,1))")
  got=$(causes)
  evidence > "$OUT/evidence.txt" 2>&1
  fix > "$OUT/fix.log" 2>&1
  until_ok || { report "$1" FAIL "$got" "still broken after fix"; check; tail -20 "$OUT/fix.log"; exit 1; }
  sleep 3; after=$(causes)
  [ "$got" = "$EXPECT" ] || { report "$1" FAIL "${got:-none}" "expected $EXPECT"; cat "$OUT/triage.txt" "$OUT/evidence.txt"; exit 1; }
  [ -z "$before$after" ] || { report "$1" FAIL "$got" "false alarm while healthy: before=[$before] after=[$after]"; t; exit 1; }
  report "$1" PASS "$got" "${took}s"
)

for s in "$@"; do run_one "$s" || fail=1; done
exit $fail
