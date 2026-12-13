/* mathtest test-case parser (math/test/mathtest.c runtests/parsetest):
   the input is a test-case file in mathtest's text format
   ("func=erf op1=3ff00000.00000000 result=... errno=... status=..."), parsed
   and dispatched into the scalar libm functions linked from libmathlib.
   mathtest.c is compiled with its main renamed to mathtest_main.  */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int mathtest_main (int, char **);
void runtests (char *, FILE *);
extern int passed, failed, declined, quiet;

int
LLVMFuzzerInitialize (int *argc, char ***argv)
{
  /* Runs mathtest's one-time setup (sorting its function table, detecting
     double endianness) on an empty test file.  */
  char *av[] = { "mathtest", "-quiet", "/dev/null", NULL };
  mathtest_main (3, av);
  return 0;
}

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
  FILE *fp = fmemopen ((void *) data, size, "r");
  if (!fp)
    return 0;
  passed = failed = declined = 0;
  quiet = 1;
  runtests ("fuzz", fp);
  fclose (fp);
  return 0;
}
