#!/usr/bin/env bash
#
# mayhem/build.sh — build this repo's fuzz harness(es). EDIT per repo.
#
# Runs inside the commit image (mayhem/Dockerfile) as `mayhem` in /mayhem. The base image
# (ghcr.io/savantenvs/base) already exports the build contract — use these, don't redefine:
#   CC, CXX             stock clang / clang++
#   LIB_FUZZING_ENGINE  -fsanitize=fuzzer   (link into each harness that has a LLVMFuzzer entry)
#   SANITIZER_FLAGS     -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer
#                       (ASan + UBSan, both set to HALT — so Mayhem catches memory AND UB defects)
#   DEBUG_FLAGS         -g -gdwarf-3   (DWARF debug info — always on for fuzz/standalone builds,
#                       independent of the sanitizer off-switch; DWARF version must be < 4)
#   RUST_DEBUG_FLAGS    -C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3
#                       (thread through RUSTFLAGS on every cargo-fuzz build)
#   GO_DEBUG_FLAGS      -gcflags=all=-N -l
#                       (thread through go build / go-fuzz-build so the linked ELF keeps symbols)
#   SRC                 /mayhem (the repo source)
#
# Contract: build EVERYTHING here — one runnable binary per fuzz harness, AND the project's test
# suite (so mayhem/test.sh only has to RUN it, never compile). Keep it ADDITIVE (build upstream as
# upstream documents; don't edit upstream files). IMPORTANT: build the PROJECT ITSELF with
# $SANITIZER_FLAGS and $DEBUG_FLAGS (not just the harness) so the fuzzed code is instrumented
# AND carries DWARF < 4 symbols — otherwise ASan/UBSan only see the harness, not the library
# you're trying to find bugs in, and backtraces won't resolve project source lines. Build the TEST
# suite with the project's NORMAL flags (a clean, independent build) so test.sh stays an honest
# functional oracle and won't false-fail on benign UB. Leave the test binary/runner where test.sh
# expects it.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

# Build knobs come from the ENVIRONMENT (overridable), with sane defaults — no if-statements,
# just parameter-expansion fallbacks. Default sanitizers are the base's ASan+UBSan (halting); override
# per build via the Dockerfile's `--build-arg SANITIZER_FLAGS="..."`.
# NB: SANITIZER_FLAGS uses `=` (no colon) on purpose — `=` only fills when the var is UNSET, so an
# explicit EMPTY value (`--build-arg SANITIZER_FLAGS=`) is honored and builds with NO sanitizers
# (useful when you want the program's natural crash / full backtrace, not an ASan report). The other
# knobs use `:=` (default on empty too). MAYHEM_JOBS sets build parallelism (falls back to nproc).
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
# DEBUG_FLAGS carries DWARF debug info INDEPENDENTLY of the sanitizer off-switch (so an empty
# SANITIZER_FLAGS still yields DWARF symbols). DWARF MUST be < 4 (Mayhem triage can't read >=4); clang-19's
# plain `-g` emits DWARF-5, so `-gdwarf-3` is explicit. Apply $DEBUG_FLAGS to the fuzz/harness/standalone
# builds (NOT the test/oracle build). Rust/Go carry the same intent via their language flags below.
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${RUST_DEBUG_FLAGS:=-C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3}"
: "${GO_DEBUG_FLAGS:=-gcflags=all=-N -l}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
# COVERAGE_FLAGS: empty by default → no effect on the normal oracle build. Set it via the Dockerfile's
# `--build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping"` to instrument the TEST
# build for source-coverage measurement (how much of the project the test suite actually exercises —
# a quality signal for the oracle; complements the anti-reward-hack sabotage check). APPEND it to the
# test build's compile+link flags in step 3 (NOT the fuzz build); after `test.sh` runs, merge with
# `llvm-profdata` and report with `llvm-cov`. Empty value is honored (`=`, not `:=`).
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS RUST_DEBUG_FLAGS GO_DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

# Upstream's flags for the math library (config.mk.dist "math-cflags"), with
# GNU vector-ABI aliases off: the harnesses call the arm_math_scalar_* names.
MATH_CFLAGS="-std=c99 -O2 -frounding-math -fexcess-precision=standard -fno-stack-protector \
 -ffp-contract=fast -fno-math-errno -fno-slp-vectorize -DWANT_ERRNO=0 -DUSE_MPFR=0 \
 -DWANT_SVE_TESTS=0 -DWANT_EXP10_TESTS=1 -DWANT_FP16_TESTS=0 -DUSE_GLIBC_ABI=0"

# 1) Upstream's own build (GNU make, x86_64, NORMAL flags): libmathlib +
#    libnetworking + the test tools mayhem/test.sh runs, i.e. upstream's
#    "make check" on x86_64: mathtest (check-math-test), rtest
#    (check-math-rtest, links libmpfr/libmpc from mayhem/Dockerfile), ulp +
#    runulp.sh (check-math-ulp, USE_MPFR=0) and test/chksum
#    (check-networking). config.mk is upstream's documented config step
#    (gitignored), regenerated here from config.mk.dist; -Werror dropped for clang.
sed -e 's/^ARCH = aarch64/ARCH = x86_64/' -e 's/ -Werror / /' config.mk.dist > config.mk.new
if cmp -s config.mk.new config.mk; then rm config.mk.new; else mv config.mk.new config.mk; fi
make -j"$MAYHEM_JOBS" CC="$CC" HOST_CC="$CC" TEST_BIN_FLAGS= \
  CFLAGS="-std=c99 -pipe -O2 -Wall -Wno-missing-braces -g $COVERAGE_FLAGS" \
  LDFLAGS="$COVERAGE_FLAGS" \
  build/bin/mathtest build/bin/rtest build/bin/ulp build/bin/runulp.sh build/bin/test/chksum \
  build/lib/libmathlib.a build/lib/libnetworking.a
# The ulp interval/limit tables (check-math-ulp's inputs) are preprocessed
# with upstream's target-specific CFLAGS (include paths + math-cflags), which
# a command-line CFLAGS would override, so they get their own make run.
U=build/math/test/inputs
make -j"$MAYHEM_JOBS" CC="$CC" HOST_CC="$CC" \
  $U/limits $U/limits_nn $U/cvals $U/itvs $U/x86_64/itvs

# 1b) mathtest-pa: upstream adds scalar/pa to libmathlib only for
#     ARCH=aarch64, so on x86_64 the stock mathtest resolves atan2f, atan2,
#     sinh(f), cosh, tanh, asinh, acosh, atanh, cbrtf, erfc(f), asin(f),
#     acos(f), atan(f), expm1(f), log1p(f) and tanf to glibc. The fuzz build
#     (step 2) does fuzz pa, so the oracle links it too: the pa sources (plus
#     the portable v_erf*_data.c tables pa erf* need), with the same NORMAL
#     flags as the library, ahead of libmathlib.a and -lm. pa's plain erf/erff
#     are localized, as in step 2, so the directed erf/erff cases keep testing
#     la (what libmathlib.a ships on x86_64). mayhem/test.sh runs the directed
#     and rtest cases through this binary.
T=build/test-pa
mkdir -p "$T/obj"
pa_objs=()
for src in math/scalar/pa/*.c math/aarch64/v_erf*_data.c; do
  o="$T/obj/$(echo "${src%.c}" | tr / _).o"
  $CC -std=c99 -pipe -O2 -Wall -Wno-missing-braces -g $MATH_CFLAGS $COVERAGE_FLAGS \
    -Imath -Imath/include -Imath/scalar -c "$src" -o "$o"
  case "$src" in
    math/scalar/pa/erf.c) llvm-objcopy --localize-symbol=erf "$o";;
    math/scalar/pa/erff.c) llvm-objcopy --localize-symbol=erff "$o";;
  esac
  pa_objs+=("$o")
done
# Same link as upstream's build/bin/mathtest (math-tools are linked -static).
$CC $COVERAGE_FLAGS -static -o build/bin/mathtest-pa \
  build/math/test/mathtest.o "${pa_objs[@]}" build/lib/libmathlib.a -lm
# Fail the build if any pa entry point still resolves outside the pa objects.
for s in atan2f atan2 sinh sinhf cosh tanh asinh acosh atanh cbrtf erfc erfcf \
         asin asinf acos acosf atan atanf expm1 expm1f log1p log1pf tanf; do
  nm "$T/obj/math_scalar_pa_$s.o" | grep -qE " T $s\$" \
    || { echo "mathtest-pa: $s is not defined by math/scalar/pa/$s.c" >&2; exit 1; }
done

# 2) The same library sources again, with $SANITIZER_FLAGS $DEBUG_FLAGS, into
#    build/fuzz/: every scalar/ha/la source (what the Makefile builds for
#    x86_64) plus scalar/pa (upstream builds it only for ARCH=aarch64, but it is
#    portable C and holds atan2f/erfc/erfinv/hyperbolics/...). la and pa both
#    alias erf/erff (pa erf* also need the portable math/aarch64/v_erf*_data.c tables); the pa copies of those two plain names are localized so the
#    archive links, and the harnesses call the arm_math_scalar_* names.
F=build/fuzz
mkdir -p "$F/obj" "$F/bin"
# -fsanitize=fuzzer-no-link (unconditional, even with empty SANITIZER_FLAGS)
# gives the library, the mathtest rig and the harness TUs SanCov edges;
# without it libFuzzer sees no coverage and Mayhem records 0 edges.
COV_FLAGS="-fsanitize=fuzzer-no-link"
FUZZ_CFLAGS="$SANITIZER_FLAGS $DEBUG_FLAGS $COV_FLAGS"
objs=()
for src in math/scalar/*.c math/scalar/ha/*.c math/scalar/la/*.c math/scalar/pa/*.c math/aarch64/v_erf*_data.c networking/chksum.c; do
  o="$F/obj/$(echo "${src%.c}" | tr / _).o"
  inc="-Imath -Imath/include -Imath/scalar -Inetworking/include"
  case "$src" in networking/*) fl="-std=c99 -O2 -fno-tree-vectorize";; *) fl="$MATH_CFLAGS";; esac
  [ "$src" = math/scalar/tgamma128.c ] && continue   # binary128 long double only
  # Two UBSan checks are relaxed on a few files, because they fire on
  # most inputs and would stop every run before it explores anything:
  #  - pa/atan2f.c biased_exponent(): __builtin_clz(fi << 9) with fi == +-0
  #    (any zero argument) -> -fno-sanitize=builtin;
  #  - the *pi routines (la/tanpi.c (int64_t)(... & 2) << 62, la/tanpif.c
  #    (int32_t ... & 2) << 30, la/sincospif.c lrintf (x) << 31) shift a
  #    set bit into the sign of a signed int for half the inputs
  #    -> -fno-sanitize=shift-base on la/*pi*.c and scalar/sincospi_4u.c.
  # Everything else, and ASan, stays halting; the differential oracle still
  # checks these functions' results.
  case "$src" in
    math/scalar/pa/atan2f.c) relax="-fno-sanitize=builtin";;
    math/scalar/la/*pi*.c|math/scalar/sincospi_4u.c) relax="-fno-sanitize=shift-base";;
    *) relax="";;
  esac
  $CC $fl $inc $FUZZ_CFLAGS $relax -c "$src" -o "$o"
  case "$src" in
    math/scalar/pa/erf.c) llvm-objcopy --localize-symbol=erf "$o";;
    math/scalar/pa/erff.c) llvm-objcopy --localize-symbol=erff "$o";;
  esac
  objs+=("$o")
done
rm -f "$F/libaor_fuzz.a"
llvm-ar rcs "$F/libaor_fuzz.a" "${objs[@]}"

# mathtest rig, main renamed so a libFuzzer harness can drive runtests().
$CC -std=c99 -O2 -fmath-errno -Imath/include -Dmain=mathtest_main $FUZZ_CFLAGS \
  -c math/test/mathtest.c -o "$F/obj/mathtest.o"
$CXX $FUZZ_CFLAGS -c mayhem/lsan_off.cc -o "$F/obj/lsan_off.o"
$CC $FUZZ_CFLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$F/obj/standalone_main.o"

# 3) Harnesses: libFuzzer binary + run-once standalone reproducer each.
for h in erf inv_trig exp_log trig hyperbolic chksum mathtest; do
  extra=()
  [ "$h" = mathtest ] && extra=("$F/obj/mathtest.o")
  $CC $FUZZ_CFLAGS -std=gnu11 -Imath/include -Inetworking/include -Imayhem/harnesses \
    -c "mayhem/harnesses/fuzz_$h.c" -o "$F/obj/fuzz_$h.o"
  $CXX $FUZZ_CFLAGS $LIB_FUZZING_ENGINE "$F/obj/fuzz_$h.o" "${extra[@]}" "$F/obj/lsan_off.o" \
    "$F/libaor_fuzz.a" -ldl -lm -o "$F/bin/fuzz_$h"
  $CXX $FUZZ_CFLAGS "$F/obj/standalone_main.o" "$F/obj/fuzz_$h.o" "${extra[@]}" "$F/obj/lsan_off.o" \
    "$F/libaor_fuzz.a" -ldl -lm -o "$F/bin/fuzz_$h-standalone"
done
