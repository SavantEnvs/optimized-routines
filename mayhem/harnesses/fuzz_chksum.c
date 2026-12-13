/* __chksum (networking/include/networking.h): Internet ones'-complement
   checksum over an arbitrary buffer.  The first input byte picks a
   misalignment 0..15; the rest is copied into an exact-size heap block at
   that offset (so ASan sees any over-read) and checksummed.  The result must
   equal a naive byte-wise RFC 1071 sum.  */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "networking.h"

static uint16_t
ref_chksum (const uint8_t *p, size_t n)
{
  /* Native-endian 16-bit words, like __chksum (the sum is byte-order
     independent up to a final swap, RFC 1071 §2(B)).  */
  uint64_t sum = 0;
  size_t i;
  for (i = 0; i + 1 < n; i += 2)
    {
      uint16_t w;
      memcpy (&w, p + i, 2);
      sum += w;
    }
  if (i < n)
    {
      uint16_t w = 0;
      memcpy (&w, p + i, 1);
      sum += w;
    }
  while (sum >> 16)
    sum = (sum & 0xffff) + (sum >> 16);
  return (uint16_t) sum;
}

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
  if (size < 1)
    return -1;
  unsigned off = data[0] & 15;
  size_t n = size - 1;
  uint8_t *blk = malloc (off + n ? off + n : 1);
  if (!blk)
    return 0;
  memcpy (blk + off, data + 1, n);
  unsigned short got = __chksum (blk + off, (unsigned) n);
  unsigned short want = ref_chksum (blk + off, n);
  if (got != want)
    {
      fprintf (stderr, "__chksum(len=%zu, off=%u) = %04x, reference %04x\n",
	       n, off, got, want);
      abort ();
    }
  free (blk);
  return 0;
}
