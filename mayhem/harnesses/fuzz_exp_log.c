/* Exponential / logarithm / power family vs system libm: pow(f), exp(f),
   exp2(f), exp10, expm1(f), log(f), log2(f), log10(f), log1p(f).
   Input: two doubles (bytes 0-15) and two floats (bytes 0-7).  */
#include "libm_diff.h"
#include "arm_math.h"

double exp10 (double);

static const struct fn_d1 d1[] = {
  { "exp", arm_math_scalar_ha_exp_f64 },
  { "exp2", arm_math_scalar_ha_exp2_f64 },
  { "exp10", arm_math_scalar_ha_exp10_f64 },
  { "log", arm_math_scalar_ha_log_f64 },
  { "log2", arm_math_scalar_ha_log2_f64 },
  { "expm1", arm_math_scalar_pa_expm1_f64 },
  { "log10", arm_math_scalar_pa_log10_f64 },
  { "log1p", arm_math_scalar_pa_log1p_f64 },
};
static const struct fn_d2 d2[] = {
  { "pow", arm_math_scalar_ha_pow_f64 },
};
static const struct fn_f1 f1[] = {
  { "expf", arm_math_scalar_ha_exp_f32 },
  { "exp2f", arm_math_scalar_ha_exp2_f32 },
  { "logf", arm_math_scalar_ha_log_f32 },
  { "log2f", arm_math_scalar_ha_log2_f32 },
  { "log10f", arm_math_scalar_ha_log10_f32 },
  { "expm1f", arm_math_scalar_pa_expm1_f32 },
  { "log1pf", arm_math_scalar_pa_log1p_f32 },
};
static const struct fn_f2 f2[] = {
  { "powf", arm_math_scalar_ha_pow_f32 },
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
