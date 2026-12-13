/*
 * Differential oracle shared by the libm fuzz harnesses.
 *
 * Each harness turns the fuzz input into IEEE-754 arguments, calls an
 * optimized-routines (AOR) scalar entry point, and compares the result with
 * the same function from the system libm (glibc), looked up through
 * dlopen("libm.so.6") so the AOR strong aliases (erf, pow, ...) linked into
 * this binary do not shadow the reference.
 *
 * A mismatch is reported and abort()ed so Mayhem/libFuzzer records it:
 *   - NaN-ness differs (one returns NaN, the other a number),
 *   - one result is infinite and the results are not identical,
 *   - the results differ by more than MAX_ULP units in the last place
 *     (results that are both tiny -- deep underflow -- are not compared).
 * MAX_ULP is far above every documented AOR bound (<= ~4 ULP) plus glibc's
 * own error, so only gross wrong answers (like the erf/atan2f bugs fixed
 * upstream) trigger it.
 */
#ifndef LIBM_DIFF_H
#define LIBM_DIFF_H

#include <dlfcn.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef MAX_ULP
#define MAX_ULP 64
#endif

static void *
ref_libm (void)
{
  static void *h;
  if (!h)
    {
      h = dlopen ("libm.so.6", RTLD_NOW | RTLD_LOCAL);
      if (!h)
	{
	  fprintf (stderr, "dlopen libm.so.6: %s\n", dlerror ());
	  abort ();
	}
    }
  return h;
}

/* NULL when the system libm lacks the function (then only the
   self-consistency checks run).  */
static void *
ref_sym (const char *name)
{
  return dlsym (ref_libm (), name);
}

static uint64_t
ulp_dist_d (double a, double b)
{
  int64_t ia, ib;
  memcpy (&ia, &a, 8);
  memcpy (&ib, &b, 8);
  if (ia < 0)
    ia = INT64_MIN - ia;
  if (ib < 0)
    ib = INT64_MIN - ib;
  return ia > ib ? (uint64_t) ia - (uint64_t) ib : (uint64_t) ib - (uint64_t) ia;
}

static uint32_t
ulp_dist_f (float a, float b)
{
  int32_t ia, ib;
  memcpy (&ia, &a, 4);
  memcpy (&ib, &b, 4);
  if (ia < 0)
    ia = INT32_MIN - ia;
  if (ib < 0)
    ib = INT32_MIN - ib;
  return ia > ib ? (uint32_t) ia - (uint32_t) ib : (uint32_t) ib - (uint32_t) ia;
}

static void
mismatch (const char *fn, double x, double y, double got, double want,
	  unsigned long long ulps)
{
  fprintf (stderr,
	   "libm mismatch: %s(%a, %a) = %a, system libm = %a (%llu ulp)\n",
	   fn, x, y, got, want, ulps);
  abort ();
}

static void
check_d (const char *fn, double x, double y, double got, double want)
{
  if (isnan (got) || isnan (want))
    {
      if (isnan (got) != isnan (want))
	mismatch (fn, x, y, got, want, ~0ULL);
      return;
    }
  if (isinf (got) || isinf (want))
    {
      if (got != want)
	mismatch (fn, x, y, got, want, ~0ULL);
      return;
    }
  if (fabs (got) < 0x1p-1000 && fabs (want) < 0x1p-1000)
    return;
  uint64_t d = ulp_dist_d (got, want);
  if (d > MAX_ULP)
    mismatch (fn, x, y, got, want, d);
}

static void
check_f (const char *fn, float x, float y, float got, float want)
{
  if (isnan (got) || isnan (want))
    {
      if (isnan (got) != isnan (want))
	mismatch (fn, x, y, got, want, ~0ULL);
      return;
    }
  if (isinf (got) || isinf (want))
    {
      if (got != want)
	mismatch (fn, x, y, got, want, ~0ULL);
      return;
    }
  if (fabsf (got) < 0x1p-120f && fabsf (want) < 0x1p-120f)
    return;
  uint32_t d = ulp_dist_f (got, want);
  if (d > MAX_ULP)
    mismatch (fn, x, y, got, want, d);
}

typedef double (*fd1) (double);
typedef double (*fd2) (double, double);
typedef float (*ff1) (float);
typedef float (*ff2) (float, float);

/* One AOR entry point and the system-libm name it must agree with.  */
struct fn_d1 { const char *ref; fd1 aor; };
struct fn_d2 { const char *ref; fd2 aor; };
struct fn_f1 { const char *ref; ff1 aor; };
struct fn_f2 { const char *ref; ff2 aor; };

#define NELEM(a) (sizeof (a) / sizeof (a)[0])

static void
run_d1 (const struct fn_d1 *t, size_t n, double x)
{
  for (size_t i = 0; i < n; i++)
    {
      double got = t[i].aor (x);
      fd1 r = (fd1) ref_sym (t[i].ref);
      if (r)
	check_d (t[i].ref, x, 0, got, r (x));
    }
}

static void
run_d2 (const struct fn_d2 *t, size_t n, double x, double y)
{
  for (size_t i = 0; i < n; i++)
    {
      double got = t[i].aor (x, y);
      fd2 r = (fd2) ref_sym (t[i].ref);
      if (r)
	check_d (t[i].ref, x, y, got, r (x, y));
    }
}

static void
run_f1 (const struct fn_f1 *t, size_t n, float x)
{
  for (size_t i = 0; i < n; i++)
    {
      float got = t[i].aor (x);
      ff1 r = (ff1) ref_sym (t[i].ref);
      if (r)
	check_f (t[i].ref, x, 0, got, r (x));
    }
}

static void
run_f2 (const struct fn_f2 *t, size_t n, float x, float y)
{
  for (size_t i = 0; i < n; i++)
    {
      float got = t[i].aor (x, y);
      ff2 r = (ff2) ref_sym (t[i].ref);
      if (r)
	check_f (t[i].ref, x, y, got, r (x, y));
    }
}

/* Arguments: the input is consumed as consecutive little-endian IEEE-754
   values; a short input is zero-padded.  */
static double
arg_d (const uint8_t *data, size_t size, size_t off)
{
  uint8_t b[8] = { 0 };
  if (off < size)
    memcpy (b, data + off, size - off < 8 ? size - off : 8);
  double v;
  memcpy (&v, b, 8);
  return v;
}

static float
arg_f (const uint8_t *data, size_t size, size_t off)
{
  uint8_t b[4] = { 0 };
  if (off < size)
    memcpy (b, data + off, size - off < 4 ? size - off : 4);
  float v;
  memcpy (&v, b, 4);
  return v;
}

/* The scalar "pa" entry points: arm_math.h declares them only for AArch64
   (where upstream's Makefile builds them), but they are portable C and
   build.sh compiles them for this target too.  */
double arm_math_scalar_pa_acos_f64 (double);
float arm_math_scalar_pa_acos_f32 (float);
double arm_math_scalar_pa_acosh_f64 (double);
float arm_math_scalar_pa_acosh_f32 (float);
double arm_math_scalar_pa_asin_f64 (double);
float arm_math_scalar_pa_asin_f32 (float);
double arm_math_scalar_pa_asinh_f64 (double);
float arm_math_scalar_pa_asinh_f32 (float);
double arm_math_scalar_pa_atan_f64 (double);
double arm_math_scalar_pa_atan2_f64 (double, double);
float arm_math_scalar_pa_atan2_f32 (float, float);
float arm_math_scalar_pa_atan_f32 (float);
double arm_math_scalar_pa_atanh_f64 (double);
float arm_math_scalar_pa_atanh_f32 (float);
double arm_math_scalar_pa_cbrt_f64 (double);
float arm_math_scalar_pa_cbrt_f32 (float);
double arm_math_scalar_pa_cosh_f64 (double);
float arm_math_scalar_pa_cosh_f32 (float);
double arm_math_scalar_pa_erf_f64 (double);
double arm_math_scalar_pa_erfc_f64 (double);
float arm_math_scalar_pa_erfc_f32 (float);
float arm_math_scalar_pa_erf_f32 (float);
double arm_math_scalar_pa_erfinv_f64 (double);
float arm_math_scalar_pa_erfinv_f32 (float);
long double arm_math_scalar_pa_erfinv_ldbl (long double);
double arm_math_scalar_pa_expm1_f64 (double);
float arm_math_scalar_pa_expm1_f32 (float);
double arm_math_scalar_pa_log10_f64 (double);
double arm_math_scalar_pa_log1p_f64 (double);
float arm_math_scalar_pa_log1p_f32 (float);
double arm_math_scalar_pa_sinh_f64 (double);
float arm_math_scalar_pa_sinh_f32 (float);
float arm_math_scalar_pa_tan_f32 (float);
double arm_math_scalar_pa_tanh_f64 (double);
float arm_math_scalar_pa_tanh_f32 (float);

#endif
