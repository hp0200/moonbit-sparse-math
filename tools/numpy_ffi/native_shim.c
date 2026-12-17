#include <stdint.h>
#include "moonbit.h"

#if defined(_WIN32)
#define MOONBIT_SPARSE_API __declspec(dllexport)
#else
#define MOONBIT_SPARSE_API __attribute__((visibility("default")))
#endif

extern int32_t mbt_spmv_f64(
    int32_t rows,
    int32_t cols,
    const void *row_ptr,
    int32_t nnz,
    const void *col_indices,
    const void *values,
    const void *x,
    void *y_out);

extern int32_t mbt_pcg_solve_f64(
    int32_t rows,
    int32_t cols,
    const void *row_ptr,
    int32_t nnz,
    const void *col_indices,
    const void *values,
    const void *b,
    double tol,
    int32_t max_iter,
    void *x_out);

static int moonbit_sparse_initialized = 0;

static void moonbit_sparse_ensure_init(void) {
  if (!moonbit_sparse_initialized) {
    moonbit_init();
    moonbit_sparse_initialized = 1;
  }
}

MOONBIT_SPARSE_API void moonbit_sparse_init(void) {
  moonbit_sparse_ensure_init();
}

MOONBIT_SPARSE_API int32_t moonbit_sparse_spmv_f64(
    int32_t rows,
    int32_t cols,
    const int32_t *row_ptr,
    int32_t nnz,
    const int32_t *col_indices,
    const double *values,
    const double *x,
    double *y_out) {
  moonbit_sparse_ensure_init();
  return mbt_spmv_f64(rows, cols, row_ptr, nnz, col_indices, values, x, y_out);
}

MOONBIT_SPARSE_API int32_t moonbit_sparse_pcg_solve_f64(
    int32_t rows,
    int32_t cols,
    const int32_t *row_ptr,
    int32_t nnz,
    const int32_t *col_indices,
    const double *values,
    const double *b,
    double tol,
    int32_t max_iter,
    double *x_out) {
  moonbit_sparse_ensure_init();
  return mbt_pcg_solve_f64(
      rows, cols, row_ptr, nnz, col_indices, values, b, tol, max_iter, x_out);
}
