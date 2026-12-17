#include <stdint.h>

int32_t moonbit_sparse_ffi_load_i32(const void *ptr, int32_t index) {
  return ((const int32_t *)ptr)[index];
}

double moonbit_sparse_ffi_load_f64(const void *ptr, int32_t index) {
  return ((const double *)ptr)[index];
}

void moonbit_sparse_ffi_store_f64(void *ptr, int32_t index, double value) {
  ((double *)ptr)[index] = value;
}
