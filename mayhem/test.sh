#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# Upstream's qmuparser self-test (src/test/ParserTest -> qmu::Test::QmuParserTester): ~15 test
# groups, hundreds of formulas each evaluated and compared against a known value / expected
# error code. Each group prints "<Group> passed" or "<Group> failed with N errors"; the run ends
# with "Test passed ( N expressions)" and the process exit code is the error count.
RUNNER="$SRC/mayhem/build/normal/src/test/ParserTest/bin/ParserTest"
if [ ! -x "$RUNNER" ]; then
  echo "test.sh: $RUNNER missing — mayhem/build.sh must build it" >&2
  emit_ctrf "qmuparser-tester" 0 1 0
  exit 1
fi
LOG="$(mktemp)"
QT_QPA_PLATFORM=offscreen "$RUNNER" </dev/null >"$LOG" 2>&1
rc=$?
cat "$LOG"
passed=$(grep -cE '^(Test[A-Za-z]+ )?passed$' "$LOG" || true)
failed=$(grep -cE 'failed with [0-9]+ errors' "$LOG" || true)
# The final summary must be present and report the expected expression count range.
if ! grep -qE '^Test passed \( *[0-9]+ +expressions\)' "$LOG"; then
  echo "test.sh: no 'Test passed' summary from the qmuparser tester" >&2
  failed=$((failed + 1))
fi
if [ "$rc" -ne 0 ]; then
  echo "test.sh: tester exited $rc" >&2
  [ "$failed" -gt 0 ] || failed=1
fi
if [ "$passed" -lt 10 ]; then
  echo "test.sh: only $passed test groups reported passing (expected >= 10)" >&2
  failed=$((failed + 1))
fi
rm -f "$LOG"
emit_ctrf "qmuparser-tester" "$passed" "$failed" 0
