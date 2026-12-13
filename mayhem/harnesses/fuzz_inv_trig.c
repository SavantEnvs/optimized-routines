/* Inverse trigonometric family: atan2(f), atan(f), asin(f), acos(f) vs
   system libm.  Input: two doubles (bytes 0-15) and two floats (bytes 0-7).  */
#include "libm_diff.h"

static const struct fn_d1 d1[] = {
  { "atan", arm_math_scalar_pa_atan_f64 },
  { "asin", arm_math_scalar_pa_asin_f64 },
  { "acos", arm_math_scalar_pa_acos_f64 },
};
static const struct fn_d2 d2[] = {
  { "atan2", arm_math_scalar_pa_atan2_f64 },
};
static const struct fn_f1 f1[] = {
  { "atanf", arm_math_scalar_pa_atan_f32 },
  { "asinf", arm_math_scalar_pa_asin_f32 },
  { "acosf", arm_math_scalar_pa_acos_f32 },
};
static const struct fn_f2 f2[] = {
  { "atan2f", arm_math_scalar_pa_atan2_f32 },
};

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
  double x = arg_d (data, size, 0), y = arg_d (data, size, 8);
  float xf = arg_f (data, size, 0), yf = arg_f (data, size, 4);
  run_d1 (d1, NELEM (d1), x);
  run_d2 (d2, NELEM (d2), x, y);
  run_f1 (f1, NELEM (f1), xf);
  run_f2 (f2, NELEM (f2), xf, yf);
  return 0;
}
