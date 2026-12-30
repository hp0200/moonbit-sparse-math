# Changelog

## [0.10.0] - 2026-12-18
### Added
- Added symmetric indefinite `LDL^T` factorization (`ldlt_factor`, `ldlt_solve`, `LDLTSolver`) with 1x1/2x2 symmetric pivoting; zero or non-finite pivots, non-symmetric inputs and dimension errors return `Err` safely.
- Added sparse eigensolvers: `lanczos_eigen` for extreme eigenpairs of symmetric matrices and `arnoldi_eigen` for Ritz value approximations of non-symmetric matrices.
- Added the plugin architecture based on `LinearSolver` and `Preconditioner` traits, with `PCGSolver`, `GMRESSolver`, `CholeskySolver` and `LDLTSolver` adapters plus `IdentityPreconditioner` / `JacobiPreconditioner`.
- Added CSV matrix I/O (`read_csv_matrix` / `write_csv_matrix`) with comma, semicolon and whitespace delimiter detection, comment/blank-line handling, dimension checks and non-finite value rejection.
- Added a Python/NumPy FFI package under `tools/numpy_ffi/` that exports CSR SpMV and PCG over a flat C ABI for both Native `ctypes` and Wasm `wasmtime` callers, verified locally on both paths.
- Added SuiteSparse real-matrix benchmarks covering SPD, symmetric indefinite, non-symmetric and rectangular matrices, with SciPy cross-checks and `docs/PERFORMANCE_REPORT.md`; added `test_data/native_baseline.json` on the four real matrices and extended the report with same-machine SciPy / Wasm release / Native release comparisons.
- Added a Native build/test CI job and verified `moon check --target native` and `moon test --target native` (289/289) locally with Clang 22.1.8 / LLD.
- Added `.gitattributes` rules that keep external benchmark, oracle and report tooling in the repository for reproducibility while excluding it from GitHub's primary language statistics.

### Changed
- **BREAKING**: Deprecated the legacy silent-failure behavior of `quick_solve`; validation, factorization and solver errors now propagate explicitly through `Result[Array[Double], SparseError]` instead of returning a zero vector.
- Updated README and FFI documentation with reproducible Native and Wasm FFI commands and local verification results.

### Verification
- `moon test` passes 289/289 on the default and Native targets, `moon test test` passes 285/285, wasm-gc/js pass 278/278, the deterministic mutation suite is at 70/70 killed, and `moon check --deny-warn --target all` passes.

## [0.9.0] - 2026-12-12
### Added
- Added the medical image convolution and browser workstation example, completing the final roadmap milestone.

### Changed
- Declared the public API stable and the project production-ready, with all 139 tests passing.

## [0.8.0] - 2026-12-12
### Added
- Added the dual-mode solver API: `quick_solve` for one-line convenience solving and expert `solve` with intelligent Cholesky / PCG / GMRES routing and diagnostic `SolverReport`.

### Changed
- Expanded the test suite to 131 tests.

## [0.7.0] - 2026-12-11
### Added
- Added the Sell-C-sigma sparse matrix format and a slice-major V128 SIMD SpMV path, improving SpMV performance by 10.3% over the CSR scalar baseline.
- Added Hopcroft-Karp structural-rank detection and solver pre-gates, so structurally rank-deficient systems are rejected before iterative solving starts.

### Changed
- Expanded the deterministic mutation suite from 36 to 52 mutants, adding coverage for solver convergence guards and Matrix Market parsing/writing boundaries.

## [0.6.0] - 2026-12-09
### Added
- Added elimination tree construction and symbolic Cholesky factorization, including fill-in prediction for sparse SPD matrices.
- Added numeric Cholesky factorization (`numeric_cholesky`) and the direct solver (`cholesky_solve`) with forward/backward substitution for exact SPD solves.
- Non-positive pivots and non-finite intermediates now return `SparseError::NumericalBreakdown` without producing NaN.

## [0.5.0] - 2026-12-01
### Added
- Added a restarted GMRES solver with Arnoldi orthogonalization and Givens rotations, providing full support for non-symmetric sparse linear systems.

## [0.4.1] - 2026-11-29
### Added
- True condition-number estimation via power iteration on `A^T * A`.
- SciPy-generated external oracle cross-checks against the real `bcsstk01` matrix.

### Changed
- CI now verifies the `wasm-gc` and `js` targets in addition to the default target.
- Unit-test and mutation gates use ratcheting lower bounds instead of exact counts.

### Fixed
- Removed `unwrap()` from the CG solver production path; numerical failures now return `SparseError::NumericalBreakdown`.
- Mutation-test catalog anchors are resolved dynamically, so source-line shifts do not break the suite.

## [0.4.0] - 2026-11-28
### Added
- Matrix Market (`.mtx`) coordinate-format read/write with automatic CSR conversion.
- Structural diagnostics for symmetry, positive definiteness, and connected components.
- Reverse Cuthill-McKee (RCM) matrix reordering for reduced bandwidth.
- Core sparse operators: addition, scalar scaling, Hadamard product, diagonal scaling, and row slicing.
- Bidirectional conversion between CSR matrices and directed adjacency lists.
- Self-contained `Complex` scalar support with a complete `Field` instance for complex SpMV.

## [0.3.1] - 2026-11-24
### Fixed
- Added `readme` field to `moon.mod` for better display on mooncakes.io.
- Updated version badge in README.

## [0.3.0] - 2026-11-24
### Added
- Support for `Float` and `Int` types via generic `Ring` trait implementation.
- COO (Coordinate) and CSC (Compressed Sparse Column) matrix formats.
- Native FFI zero-copy memory sharing for WebAssembly.
- SIMD (V128) vectorization for SpMV, improving performance by ~17%.

### Changed
- **BREAKING**: Restructured project directory into `src/core`, `src/ops`, `src/solvers`, `src/algebra`, and `src/wasm`.
- Integrated local generic algebra traits for generic algebra operations.
- Optimized SpGEMM using Sparse Accumulator (SPA) for zero-allocation.

### Fixed
- Robust error handling for singular or non-positive-definite matrices in the PCG solver.
