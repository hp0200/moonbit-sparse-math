# Changelog

## [0.11.0] - 2027-01-01
### Added
- 功能补齐包 1/3（Issue #172）：新增迭代求解器 `fgmres_*`（灵活 GMRES(m)）、`minres_*`（对称不定）、`lsqr_*`（矩形最小二乘）、`tfqmr_*`；新增预条件器 `ILUTPreconditioner`、`BlockJacobiPreconditioner`、`PolynomialPreconditioner`；新增非对称稀疏 LU `sparse_lu_*`（部分主元、转置求解、多 RHS 与残差校正迭代精化）。
- 功能补齐包 2/3（Issue #174）：新增 COLAMD 风格列近似最小度排序 `colamd_ordering(_checked)`；新增 shift-and-invert Lanczos（复用稀疏 LU / Cholesky / LDLT 或显式 solve 回调）、广义对称特征值 `A x = λ M x`（Cholesky 白化 + 三值 SPD 校验）、显式重启 Arnoldi 与实 Schur 分解/块重排（`real_schur_decomposition` / `real_schur_reorder`）。
- 功能补齐包 3/3（Issue #176）：新增幂迭代 PageRank（`pagerank` / `pagerank_checked` / `pagerank_with_initial` / `pagerank_with_report`，含悬挂节点均匀分配、初始向量、阻尼/容差校验与残差历史）；新增 Bool 与 MinPlus 半环稀疏乘积（`bool_spgemm(_checked)` / `minplus_spgemm(_checked)`）；新增 LIL / DIA 存储变体（`LILMatrix`、`DIAMatrix`、CSR↔LIL/DIA 转换与 SpMV）。
- 新增公开 API 与类型全部由根门面 `lib.mbt` 重导出，`.mbti` 由工具生成；新增手算、稠密参考对拍、边界（空/矩形/0 列/重复/悬挂节点/无穷/非法参数/畸形输入）与固定种子随机测试。

### Changed
- 版本更新为 `0.11.0`；README、VERIFICATION、docs/CONTRACTS、docs/API_CONVENTIONS、docs/API_REFERENCE、docs/PERFORMANCE_REPORT 及相关基准/说明文档同步 0.11.0 最终基线、完整能力矩阵与 MoonBit rc3 工具链/零 Luna 依赖说明，移除过期测试数字与旧 Roadmap。
- 性能报告生成器同步当前验证基线，`python tools/render_performance_report.py --check` 校验报告与基线一致；未改动生产算法、公开 API 默认行为、`SparseError` 语义、benchmark 输入或 P-01 证明边界。

### Verification
- 最终验证基线：`moon test --target native` / `--release` 与 wasm 均为 441/441，`moon test test --target native` 为 437/437，wasm-gc/js 均为 427/427，Harness small/medium 各 130/130，确定性变异测试 70/70 killed（100%），`moon fmt --check`、`moon check --target all --deny-warn` 与 `python tools/render_performance_report.py --check` 通过。
- `moon prove src/contracts_proof` 的 4 条 `proven` 仍仅为 `FixedArray<Int32>` / `Int32` 独立模型证书（Windows 上经 `tools/prove_windows.ps1` 等价复算得到 `valid: 4 / invalid: 0`），不代表生产 CSR/算法已被证明。

### Known limitations
- Production numerical semantics, IEEE-754 floating point/tolerance, SIMD, FFI/Wasm export refinement and C1-C6 business semantics remain unproved; C1-C6 stay `unknown / runtime-only`.
- P-01 full production-code formal verification remains blocked by MoonBit rc3 `moonc-prove` frontend gaps (`Array` / `Double` / `String` / `Result` / SIMD / FFI); `#169` fake full-coverage branch remains cleaned and not merged.
- Windows `moon prove` retains the `\\?\` verbatim path anomaly; `tools/prove_windows.ps1` remains the documented equivalent workaround for the 4 model-certificate goals and is not a production proof.

## [0.10.0] - 2026-12-18
### Added
- Added symmetric indefinite `LDL^T` factorization (`ldlt_factor`, `ldlt_solve`, `LDLTSolver`) with 1x1/2x2 symmetric pivoting; zero or non-finite pivots, non-symmetric inputs and dimension errors return `Err` safely.
- Added sparse eigensolvers: `lanczos_eigen` for extreme eigenpairs of symmetric matrices and `arnoldi_eigen` for Ritz value approximations of non-symmetric matrices.
- Added the plugin architecture based on `LinearSolver` and `Preconditioner` traits, with `PCGSolver`, `GMRESSolver`, `CholeskySolver` and `LDLTSolver` adapters plus `IdentityPreconditioner` / `JacobiPreconditioner`.
- Added CSV matrix I/O (`read_csv_matrix` / `write_csv_matrix`) with comma, semicolon and whitespace delimiter detection, comment/blank-line handling, dimension checks and non-finite value rejection.
- Added a Python/NumPy FFI package under `tools/numpy_ffi/` that exports CSR SpMV and PCG over a flat C ABI for both Native `ctypes` and Wasm `wasmtime` callers, verified locally on both paths.
- Added SuiteSparse real-matrix benchmarks covering SPD, symmetric indefinite, non-symmetric and rectangular matrices, with SciPy cross-checks and `docs/PERFORMANCE_REPORT.md`; added `test_data/native_baseline.json` on the four real matrices and extended the report with same-machine SciPy / Wasm release / Native release comparisons.
- Added a Native build/test CI job and verified `moon check --target native` and `moon test --target native` locally with Clang 22.1.8 / LLD (final baseline: 382/382).
- Added `.gitattributes` rules that keep external benchmark, oracle and report tooling in the repository for reproducibility while excluding it from GitHub's primary language statistics.

### Changed
- **BREAKING**: Deprecated the legacy silent-failure behavior of `quick_solve`; validation, factorization and solver errors now propagate explicitly through `Result[Array[Double], SparseError]` instead of returning a zero vector.
- Updated README and FFI documentation with reproducible Native and Wasm FFI commands and local verification results.

### Verification
- 最终验证基线（Issue #170 同步）：`moon test` 382/382（native/wasm）、`moon test test` 378/378、wasm-gc/js 368/368、Harness small/medium 各 130/130、确定性变异测试 70/70 killed（100%）、`moon prove src/contracts_proof` 4 goals proved（仅 `FixedArray<Int32>` / `Int32` 独立模型证书）、`moon fmt --check` 与 `moon check --target all --deny-warn` 通过。

## [0.9.0] - 2026-12-12
### Added
- Added the medical image convolution and browser workstation example, completing the final roadmap milestone.

### Changed
- Declared the public API stable and the project production-ready, with all tests passing at that release.

## [0.8.0] - 2026-12-12
### Added
- Added the dual-mode solver API: `quick_solve` for one-line convenience solving and expert `solve` with intelligent Cholesky / PCG / GMRES routing and diagnostic `SolverReport`.

### Changed
- Expanded the test suite.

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
