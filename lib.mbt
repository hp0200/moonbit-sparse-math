///|
pub using @core {
  type BSRMatrix,
  type CooMatrix,
  type CscMatrix,
  type SparseError,
  type SparseMatrix,
  bsr_to_csr,
  coo_to_csc,
  csc_to_coo,
  csc_to_csr,
  csr_to_bsr,
  csr_to_csc,
  from_coo,
  from_dense,
  spmv,
  spmv_simd,
  to_coo,
  to_dense,
  transpose,
}

///|
pub using @ops {matmul, spgemm_simd}

///|
pub using @solvers {
  build_elimination_tree,
  cg_solve,
  cholesky_solve,
  gmres_solve,
  numeric_cholesky,
  pcg_solve,
  quick_solve,
  solve,
  symbolic_cholesky,
  type SolverConfig,
  type SolverReport,
}

///|
pub using @algebra {
  estimate_condition_number,
  estimate_conditioning,
  is_diagonally_dominant,
  to_csc,
}

///|
#cfg(any(target="wasm", target="wasm-gc"))
pub using @wasm {run_sir_web_zero_copy, sir_result_count, sir_result_ptr}
