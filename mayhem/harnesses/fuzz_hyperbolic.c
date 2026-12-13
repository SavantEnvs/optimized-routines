/* Hyperbolic family and cube root: sinh(f), cosh(f), tanh(f), asinh(f),
   acosh(f), atanh(f), cbrt(f) vs system libm.  Input: 8 bytes.  */
#include "libm_diff.h"

static const struct fn_d1 d1[] = {
  { "sinh", arm_math_scalar_pa_sinh_f64 },
  { "cosh", arm_math_scalar_pa_cosh_f64 },
  { "tanh", arm_math_scalar_pa_tanh_f64 },
  { "asinh", arm_math_scalar_pa_asinh_f64 },
  { "acosh", arm_math_scalar_pa_acosh_f64 },
  { "atanh", arm_math_scalar_pa_atanh_f64 },
  { "cbrt", arm_math_scalar_pa_cbrt_f64 },
};
static const struct fn_f1 f1[] = {
  { "sinhf", arm_math_scalar_pa_sinh_f32 },
  { "coshf", arm_math_scalar_pa_cosh_f32 },
  { "tanhf", arm_math_scalar_pa_tanh_f32 },
  { "asinhf", arm_math_scalar_pa_asinh_f32 },
  { "acoshf", arm_math_scalar_pa_acosh_f32 },
  { "atanhf", arm_math_scalar_pa_atanh_f32 },
  { "cbrtf", arm_math_scalar_pa_cbrt_f32 },
};

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
  run_d1 (d1, NELEM (d1), arg_d (data, size, 0));
  run_f1 (f1, NELEM (f1), arg_f (data, size, 0));
  return 0;
}
