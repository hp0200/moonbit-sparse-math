#include <stdint.h>
#include <stddef.h>

/*
 * Native alignment support for the A1 runtime memory layer.
 *
 * MoonBit FixedArray[Double] is passed to C as a double* pointing at the
 * first element.  The runtime does not guarantee 64-byte aligned MoonBit heap
 * arrays, so AlignedBlock allocates up to 8 extra doubles and uses these
 * helpers to choose and verify a logical 64-byte aligned starting offset.
 * Non-native targets use the explicit logical-chunk fallback in alignment.mbt.
 */
int32_t mbt_runtime_alignment_offset_f64(double *ptr, int32_t alignment_bytes) {
  if (ptr == NULL || alignment_bytes <= 0) {
    return 0;
  }
  uintptr_t align = (uintptr_t)alignment_bytes;
  uintptr_t addr = (uintptr_t)ptr;
  uintptr_t rem = addr % align;
  if (rem == 0) {
    return 0;
  }
  uintptr_t pad = align - rem;
  return (int32_t)(pad / sizeof(double));
}

int32_t mbt_runtime_is_aligned_f64(double *ptr, int32_t offset, int32_t alignment_bytes) {
  if (ptr == NULL || alignment_bytes <= 0 || offset < 0) {
    return 0;
  }
  uintptr_t addr = (uintptr_t)(ptr + offset);
  return (addr % (uintptr_t)alignment_bytes) == 0 ? 1 : 0;
}
