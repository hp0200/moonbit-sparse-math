///|
pub using @core {
  type BSRMatrix,
  type CooMatrix,
  type CscMatrix,
  type SellMatrix,
  type SparseError,
  type SparseMatrix,
  apply_ordering,
  bsr_to_csr,
  cols,
  coo_to_csc,
  csc_to_coo,
  csc_to_csr,
  csr_to_bsr,
  csr_to_csc,
  csr_to_sell,
  from_coo,
  from_coo_checked,
  from_dense,
  from_dense_checked,
  rcm_ordering,
  read_csv_matrix,
  read_mtx,
  spmv,
  spmv_sell_scalar,
  spmv_sell_simd,
  spmv_simd,
  to_coo,
  to_dense,
  transpose,
  write_csv_matrix,
  write_mtx,
}

///|
pub using @ops {matmul}

///|
pub using @solvers {
  arnoldi_eigen,
  arnoldi_eigen_with_residuals,
  build_elimination_tree,
  cg_solve,
  cholesky_solve,
  gmres_solve,
  gmres_solve_with_callback,
  is_structurally_singular,
  lanczos_eigen,
  lanczos_eigen_with_options,
  ldlt_factor,
  ldlt_solve,
  numeric_cholesky,
  pcg_solve,
  pcg_solve_preconditioned_with_iterations,
  pcg_solve_typed,
  pcg_solve_typed_with_callback,
  pcg_solve_typed_with_preconditioner,
  quick_solve,
  solve,
  structural_rank,
  symbolic_cholesky,
  trait LinearSolver,
  trait Preconditioner,
  type ArnoldiRitzValue,
  type CholeskySolver,
  type GMRESSolver,
  type ILU0Preconditioner,
  type IdentityPreconditioner,
  type JacobiPreconditioner,
  type LDLTFactors,
  type LDLTSolver,
  type LanczosEigenpair,
  type LanczosOptions,
  type PCGSolver,
  type SolverConfig,
  type SolverIteration,
  type SolverReport,
}

///|
pub using @algebra {
  estimate_condition_number,
  estimate_conditioning,
  is_diagonally_dominant,
  is_positive_definite,
  is_symmetric,
  to_csc,
}

///|
#cfg(any(target="wasm", target="wasm-gc"))
pub using @wasm {run_sir_web_zero_copy, sir_result_count, sir_result_ptr}
