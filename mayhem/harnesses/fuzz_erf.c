/* erf family: AOR la/pa erf, erff, erfc, erfcf vs system libm; erfinv(f/l)
   checked by round-tripping through the system erf.  Input: 8 bytes, read
   as one double and (the first 4 bytes) as one float.  */
#include "libm_diff.h"
#include "arm_math.h"

static const struct fn_d1 d1[] = {
  { "erf", arm_math_scalar_la_erf_f64 },
  { "erf", arm_math_scalar_pa_erf_f64 },
  { "erfc", arm_math_scalar_pa_erfc_f64 },
};
static const struct fn_f1 f1[] = {
  { "erff", arm_math_scalar_la_erf_f32 },
  { "erff", arm_math_scalar_pa_erf_f32 },
  { "erfcf", arm_math_scalar_pa_erfc_f32 },
};

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
  double x = arg_d (data, size, 0);
  float xf = arg_f (data, size, 0);
  run_d1 (d1, NELEM (d1), x);
  run_f1 (f1, NELEM (f1), xf);

  /* erfinv has no glibc counterpart: erf(erfinv(x)) must give back x.  */
  double r = arm_math_scalar_pa_erfinv_f64 (x);
  float rf = arm_math_scalar_pa_erfinv_f32 (xf);
  long double rl = arm_math_scalar_pa_erfinv_ldbl ((long double) x);
  if (fabs (x) < 1)
    {
      check_d ("erf(erfinv)", x, 0, erf (r), x);
      check_d ("erfl(erfinvl)", x, 0, (double) erfl (rl), x);
    }
  if (fabsf (xf) < 1)
    check_f ("erff(erfinvf)", xf, 0, erff (rf), xf);
  return 0;
}
