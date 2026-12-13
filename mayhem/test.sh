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

# Upstream's own "make check" on x86_64 (Makefile `check`), each suite run the
# way its Dir.mk rule runs it, over the tools mayhem/build.sh built with
# upstream's normal flags. Counts are summed into one CTRF report.
P=0 F=0
pass() { P=$(( P + $1 )); }
fail() { F=$(( F + $1 )); }
need() { for b in "$@"; do [ -x "$b" ] || { echo "missing $b — mayhem/build.sh did not build it" >&2; fail 1; return 1; }; done; }

# mathtest prints "Completed. Passed N, failed M"; a near-empty run means the
# rig or the library was neutered, not that it passed.
mathtest_summary() { # <name> <output> <exit code> <minimum passes>
  local line p f
  line=$(echo "$2" | grep -E '^Completed\. Passed [0-9]+, failed [0-9]+' | tail -n 1)
  if [ -z "$line" ]; then echo "$1: mathtest printed no summary (exit $3)" >&2; fail 1; return; fi
  p=$(echo "$line" | sed -E 's/^Completed\. Passed ([0-9]+), failed ([0-9]+).*/\1/')
  f=$(echo "$line" | sed -E 's/^Completed\. Passed ([0-9]+), failed ([0-9]+).*/\2/')
  echo "$1: passed $p, failed $f"
  if [ "$3" -ne 0 ] && [ "$f" -eq 0 ]; then f=1; fi
  if [ "$p" -lt "$4" ]; then echo "$1: only $p passes (< $4)" >&2; f=$(( f + 1 )); fi
  pass "$p"; fail "$f"
}

# mathtest-pa is upstream's mathtest linked with math/scalar/pa ahead of -lm
# (mayhem/build.sh step 1b): upstream builds pa only for aarch64, so the stock
# x86_64 mathtest would check glibc's atan2f/sinh/expm1/... instead of the pa
# code the fuzz targets exercise. It runs both mathtest-driven suites.
MT=build/bin/mathtest-pa

# 1) check-math-test: every directed case in math/test/testcases/directed/*.tst
#    (input bits -> expected result bits, ULP tolerance, errno/status).
if need "$MT"; then
  out=$(cat math/test/testcases/directed/*.tst | "$MT" 2>&1); rc=$?
  echo "$out" | grep -E 'FAIL|malformed' | tail -n 40
  mathtest_summary check-math-test "$out" "$rc" 1000
fi

# 2) check-math-rtest: rtest (MPFR/MPC reference) expands the random test specs
#    into known-answer cases, which mathtest then checks.
if need build/bin/rtest "$MT"; then
  out=$(cat math/test/testcases/random/*.tst | build/bin/rtest | "$MT" 2>&1); rc=$?
  echo "$out" | grep -E 'FAIL|malformed' | tail -n 40
  mathtest_summary check-math-rtest "$out" "$rc" 100000
fi

# 3) check-math-ulp: runulp.sh runs ./ulp over every interval in upstream's
#    tables, in all four rounding modes, against each routine's ULP limit; ulp
#    prints one PASS/FAIL line per interval. Same environment as Dir.mk's rule.
if need build/bin/runulp.sh build/bin/ulp; then
  U=build/math/test/inputs
  out=$(ULPFLAGS="" LIMITS=../../$U/limits ARCH_ITVS=../../$U/x86_64/itvs GEN_ITVS=../../$U/itvs \
        CVALS=../../$U/cvals FUNC= WANT_SVE_TESTS=0 USE_MPFR=0 build/bin/runulp.sh 2>&1); rc=$?
  p=$(echo "$out" | grep -c '^PASS'); f=$(echo "$out" | grep -c '^FAIL')
  echo "$out" | grep -E '^(FAIL|ERROR)' | head -n 40
  echo "check-math-ulp: passed $p, failed $f (exit $rc)"
  if [ "$rc" -ne 0 ] && [ "$f" -eq 0 ]; then f=1; fi
  if [ "$p" -lt 300 ]; then echo "check-math-ulp: only $p passes (< 300)" >&2; f=$(( f + 1 )); fi
  pass "$p"; fail "$f"
fi

# 4) check-networking: test/chksum checks each __chksum implementation against
#    its own reference sum for every offset 0..254 x size 0..256 and for sizes
#    up to the pool size, then prints "Verifying...OK" (it exits 1 on a mismatch).
#    Upstream's command line as is: a small -n makes its benchmark divide by 0 ms.
if need build/bin/test/chksum; then
  for impl in simple scalar; do
    out=$(build/bin/test/chksum -i "$impl" 2>&1); rc=$?
    if [ "$rc" -eq 0 ] && echo "$out" | grep -q '^Verifying\.\.\.OK$'; then
      echo "check-networking chksum -i $impl: OK"; pass 1
    else
      echo "check-networking chksum -i $impl: FAILED (exit $rc)" >&2
      echo "$out" | grep -E 'Invalid|Verifying' | head -n 5 >&2
      fail 1
    fi
  done
fi

emit_ctrf aor-make-check "$P" "$F" 0
