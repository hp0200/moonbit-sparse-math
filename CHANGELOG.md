# Changelog

## [1.0.0] - 2026-12-12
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
- Integrated with Luna-Flow ecosystem for generic algebra operations.
- Optimized SpGEMM using Sparse Accumulator (SPA) for zero-allocation.

### Fixed
- Robust error handling for singular or non-positive-definite matrices in the PCG solver.
