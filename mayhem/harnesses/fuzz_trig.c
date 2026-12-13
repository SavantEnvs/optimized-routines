/* Trigonometric family: sinf, cosf, sincosf, tanf, sinpi(f), cospi(f),
   tanpi(f), sincospi(f).  sinf/cosf/tanf compare with system libm; the
   *pi functions with glibc's when it has them (glibc >= 2.41); the sincos
   variants must agree with the separate sin and cos.  Input: 8 bytes.  */
#include "libm_diff.h"
#include "arm_math.h"

double sinpi (double);
double cospi (double);
double tanpi (double);
float sinpif (float);
float cospif (float);
float tanpif (float);
void sincospi (double, double *, double *);
void sincospif (float, float *, float *);

static const struct fn_d1 d1[] = {
  { "sinpi", sinpi },
  { "cospi", cospi },
  { "tanpi", tanpi },
};
static const struct fn_f1 f1[] = {
  { "sinf", arm_math_scalar_ha_sin_f32 },
  { "cosf", arm_math_scalar_ha_cos_f32 },
  { "tanf", arm_math_scalar_pa_tan_f32 },
  { "sinpif", sinpif },
  { "cospif", cospif },
  { "tanpif", tanpif },
};

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
  double x = arg_d (data, size, 0);
  float xf = arg_f (data, size, 0);
  run_d1 (d1, NELEM (d1), x);
  run_f1 (f1, NELEM (f1), xf);

  float s, c;
  arm_math_scalar_ha_sincos_f32 (xf, &s, &c);
  check_f ("sincosf.sin", xf, 0, s, arm_math_scalar_ha_sin_f32 (xf));
  check_f ("sincosf.cos", xf, 0, c, arm_math_scalar_ha_cos_f32 (xf));
  sincospif (xf, &s, &c);
  check_f ("sincospif.sin", xf, 0, s, sinpif (xf));
  check_f ("sincospif.cos", xf, 0, c, cospif (xf));
  double sd, cd;
  sincospi (x, &sd, &cd);
  check_d ("sincospi.sin", x, 0, sd, sinpi (x));
  check_d ("sincospi.cos", x, 0, cd, cospi (x));
  return 0;
}
