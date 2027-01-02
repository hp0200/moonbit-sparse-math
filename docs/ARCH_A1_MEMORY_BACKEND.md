# 架构优化 A1：统一内存层、后端抽象与 Portable 适配

> 本文件记录 Issue #182（A1）的真实落点、公共接口、生命周期/兼容契约和测试覆盖。A1 不实现 A2–A5 英雄内核、并行求解管线或 WebGPU 后端；不修改既有公开 API 默认行为、`SparseError`、既有测试期望、benchmark 输入语义或 P-01 阻塞说明。

## 1. 模块落点

核心实现位于 `src/runtime/`（MoonBit `.mbt`，仅 native 对齐探针附带 `native_stub.c`）：

| 文件 | 内容 |
| --- | --- |
| `src/runtime/memory.mbt` | `BufferPool`、`BufferPoolConfig`、`PooledBuffer`、`BufferPoolStats` |
| `src/runtime/alignment.mbt` | `AlignedBlock`、`AlignmentMode`、64B 对齐能力探针与回退 |
| `src/runtime/workspace.mbt` | `Workspace`、PCG/FGMRES/BiCGSTAB/SpGEMM 临时缓冲准备与复用、通用 double/int/bitmap 临时槽、workspace SpGEMM |
| `src/runtime/symbolic_plan.mbt` | `SymbolicPlan` 及 SpGEMM/消去树/Cholesky/LU/预条件/排序缓存 |
| `src/runtime/view.mbt` | `SparseMatrixView` 七格式零拷贝/惰性视图、切片/转置/置换、校验、workspace 分块转换为 CSR |
| `src/runtime/backend.mbt` | `ComputeBackend` trait、能力探测、`PortableScalarBackend`、`CoreSimdBackend`、`BackendRouter` 与路由/回退 |
| `src/runtime/portable_solvers.mbt` | 现有公开 API 适配器，以及使用 Workspace 的 Portable PCG/BiCGSTAB/GMRES/FGMRES 参考路径 |
| `src/runtime/validation.mbt` | 共享 CSR 校验、有限性检查、结构指纹 |

根门面 `lib.mbt` 通过 `pub using @runtime` 重导出全部新公开类型/函数/trait；`.mbti` 由 `moon check` 生成。既有 `src/core`、`src/ops`、`src/solvers`、`src/algebra` 生产算法文件未修改，旧调用保持兼容。

## 2. 统一内存层

### 2.1 BufferPool

- 尺寸分级：最小类为 8 个 `f64`（64B 分块），之后按 2 倍幂增长；`acquire(length)` 返回容量不小于请求长度的 `PooledBuffer` 租约。
- 复用：释放后的阵列进入对应类空闲栈；再次同尺寸/同类申请直接复用，不产生新的底层 `Array[Double]` 分配。
- 预算：`BufferPoolConfig.budget_bytes` 限制保留在空闲缓存中的总字节数，`max_cached_buffers_per_class` 限制每类缓存个数；超限释放显式记入 `drops`，`trim`/`clear` 清空空闲缓存。
- 生命周期：`acquire` 增加 `active_leases`/`live_bytes`；`release` 只允许一次，重复释放返回 `Err(DimensionMismatch)` 并增加 `invalid_releases`；释放不清零内容，调用方不得在释放后访问；`acquire_zeroed` 提供显式清零入口。
- 可测计数：`BufferPoolStats` 暴露 `allocations`、`allocation_bytes`、`reuses`、`releases`、`drops`、`invalid_releases`、`active_leases`、`live_bytes`、`cached_buffers`、`cached_bytes`、`peak_live_bytes` 等。

### 2.2 Workspace

- 基于 `BufferPool` 的命名槽位，重复请求容量可容纳时返回同一数组实例并增加 `reuse_hits`；扩容才重新向池申请并增加 `grow_count`。
- 专用准备接口：
  - `prepare_pcg(n)`：`r`、`z`、`p`、`ap`；
  - `prepare_fgmres(n, restart)`：扁平 `basis`、`z_basis` 与 `w`、`r`；
  - `prepare_bicgstab(n)`：`r`、`r_hat`、`p`、`v`、`s`、`t`；
  - `prepare_spgemm(cols)`：稠密 `acc` 与 touched bitmap。
- 通用临时槽：`temp_doubles` / `temp_doubles_zeroed` / `temp_ints` / `temp_words`；数组容量可能因尺寸分级大于逻辑请求长度，调用方按逻辑长度使用前 `n` 项。
- `Workspace::spgemm_numeric` 直接使用可复用的 `acc` + touched bitmap 完成真实 SpGEMM，结果与 `@ops.matmul` 对拍。
- `portable_{pcg,bicgstab,gmres,fgmres}_solve_with_workspace` 使用上述 Workspace 缓冲实现真实 Portable 求解路径（Jacobi PCG、BiCGSTAB、重启 GMRES、灵活 FGMRES），用于验证预分配复用和与既有求解器结果对拍；既有 `@solvers` 默认路径不变。

### 2.3 64B 对齐分块

- `AlignedBlock` 按 64B（8 个 `f64`）整块向上取整分配并额外预留至多 8 个 `f64` 的偏移空间。
- Native：`native_stub.c` 提供 `mbt_runtime_alignment_offset_f64` 与 `mbt_runtime_is_aligned_f64`，用真实指针地址计算逻辑起点偏移并验证 `(ptr + offset*8) % 64 == 0`；验证成功报告 `AddressAligned64`，失败则回退 `LogicalChunkFallback`。
- Wasm/Wasm-GC/JS 等无可移植指针地址对齐证明的目标：不伪造对齐，显式报告 `LogicalChunkFallback`（offset 0，仍按 64B 整块分配），能力探针 `alignment_64 == false` 并说明原因。
- `get`/`set`/`fill` 均越界检查并返回 `SparseError`，不 panic。

### 2.4 SymbolicPlan 缓存

- 结构指纹：`runtime_matrix_structural_fingerprint` 对行列数、`row_ptr`、`col_indices` 与显式零标志做确定性 62 位混合；复用键包含计划类型、参数与双方矩阵指纹。
- 缓存类别：
  - `spgemm_pattern(a, b)`：真实结构遍历得到 `A*B` 符号模式（升序列、无数字消去）；
  - `elimination_tree(a)`：调用 `@solvers.build_elimination_tree`；
  - `cholesky_pattern(a, ordered~)`：调用 `@solvers.symbolic_cholesky`，区分自然序与 ordered 键；
  - `lu_pattern(a)`：自然行序 + 符号行主元的稀疏高斯消去填充模式（L 严格下三角、U 含对角）；
  - `preconditioner_pattern(a, kind, fill_limit~, drop_tolerance~, block_size~)`：ILU0/IC0/ILUT/BlockJacobi/SSOR/Polynomial 的真实模式/因子规模计划；
  - `ordering(a, algorithm)`：RCM/最小度/AMD/COLAMD 置换结果。
- 命中/未命中：`SymbolicPlanStats` 记录各类条目数、`hits`、`misses`、`total_entries`；命中返回缓存数组的防御性副本，`clear` 清空并重置统计。

## 3. SparseMatrixView

- 七种格式均有零拷贝借用构造：`from_csr`、`from_csc`、`from_coo`、`from_bsr`、`from_sell`、`from_lil`、`from_dia`；视图直接持有原格式结构及其数组，`is_zero_copy()`、`is_borrowed()` 为 true，修改源数组会立即反映到视图 `spmv`。
- 惰性变换：`row_slice(start, end)`、`transpose()`、`permute(row_perm, col_perm)` 只更新轻量索引映射（identity/range/explicit + inverse），不复制矩阵数值/列索引；可任意组合（含切片+转置+置换）。
- 生命周期/所有权：视图借用源存储；调用方需保持源对象存活且不在使用期间修改源结构数组（单线程契约），映射数组由视图自身持有；`is_transformed()` 指示是否存在惰性变换。
- 校验：`validate` 与 `spmv` 检查各格式结构（CSR/CSC/COO/BSR/SELL/LIL/DIA 的指针、索引、偏移、块长、置换一致性）、边界与非有限值；结构/越界错误返回 `DimensionMismatch`，非有限值/非有限向量/溢出返回 `NumericalBreakdown`。
- 转换：`to_csr_with_workspace(workspace, chunk_rows~)` 对未变换 CSR 视图直接返回原 CSR（零拷贝）；其它格式或变换视图按逻辑行分块，复用 Workspace 的 `double/int` 临时槽完成计数、填充与行内排序，不构造全量中间矩阵副本；输出保留矩阵坐标重复并按行升序列出。

## 4. ComputeBackend 与能力探测

### 4.1 trait 与 Portable 保底

`ComputeBackend` trait 覆盖：

- `spmv`
- `spgemm_symbolic`
- `spgemm_numeric`
- `dot`
- `axpy`
- `norm2`

`PortableScalarBackend` 为纯 MoonBit 标量实现：显式校验维度/有限性，SpGEMM 数值路径委托既有 `@ops.matmul` 适配器，所有操作全功能可用。`CoreSimdBackend` 仅把既有 `@core.spmv_simd` 包装为 SpMV 候选后端，其余操作明确不支持。

### 4.2 运行时能力探测

`probe_backend_capabilities()` 返回 `BackendCapabilities`：

- 目标：编译目标名 `native` / `wasm` / `wasm-gc` / `js`；
- SIMD：实际执行 2×2 f64x2 CSR SpMV 功能探针并与标量结果比较，而非硬编码 true；`wasm_v128` 仅在 wasm-like 目标上结合该探针；
- 线程数：读取运行时环境变量 `MOONBIT_RUNTIME_THREADS` / `OMP_NUM_THREADS` / `NUMBER_OF_PROCESSORS`，无可用值时如实回退 1 并记录 detail；
- 对齐：通过 `AlignedBlock` 实际指针验证结果报告 `alignment_64` 与 `LogicalChunkFallback` 原因；
- Wasm 宿主能力：`js` 目标通过真实 JS 全局探针返回 `SharedArrayBuffer` / `Worker` / `navigator.gpu`（WebGPU adapter 请求是异步的，探测只报告 API 存在性）；`wasm`/`wasm-gc` 目标在没有 JS 宿主绑定编译时如实报告 false 与原因。

### 4.3 路由与回退

`BackendRouter` 持有 Portable 保底、`RouterPolicy` 与能力快照；无矩阵 ID 硬编码：

- `RouterPolicy` 控制偏好（`PortableOnly` / `Auto` / `SimdWhenAvailable`）、是否与 Portable 对拍校验、SpMV 最小 nnz 阈值、是否要求已验证 64B 对齐；
- 候选不支持、探测不可用、低于规模阈值、不满足对齐或偏好为 PortableOnly 时，明确给出 `fallback_reason` 并回退 `PortableScalarBackend`；
- 候选报错时记录错误原因并回退；
- 候选结果与 Portable 标量参考不一致时：`consistent=false`、`fallback_reason` 报告不一致、路由器 `mismatch_count` 递增，并返回 Portable 结果；
- 路由覆盖 SpMV、SpGEMM 符号/数值、dot、axpy、norm2；测试用注入的错误/不一致/正确候选后端验证全部路径。

## 5. 兼容策略

- 既有公开 API 的签名、默认行为、错误类型（`SparseError`）及测试期望保持不变；
- `adapter_spmv_csr`、`adapter_spgemm_*`、`adapter_dot/axpy/norm2` 与 `adapter_{pcg,gmres,fgmres,bicgstab}_solve` 提供兼容适配入口：前者走 `PortableScalarBackend`，后者直接委托既有 `@solvers` 公共 API；
- 新 API 全部经根门面 `lib.mbt` 重导出，旧调用不需要迁移；
- 未引入 BLAS/LAPACK/METIS/MKL，核心算法和内存层均留在 MoonBit `.mbt`（仅 native 对齐偏移 C stub）；
- 未实现 A2–A5 英雄内核/WebGPU/求解管线性能重写，未修改 P-01 阻塞说明。

## 6. 测试覆盖

新增测试文件：

- `test/arch_a1_memory_test.mbt`：BufferPool 尺寸类复用/预算/裁剪/重复释放/零长度/无效参数；AlignedBlock 64B Native 验证与非 Native 回退/越界；Workspace 四类准备接口复用、SpGEMM workspace 数值、清理与错误；Portable PCG/BiCGSTAB/GMRES/FGMRES 与既有求解器对拍；SymbolicPlan 六类缓存命中/防御拷贝/清空/统计。
- `test/arch_a1_view_test.mbt`：CSR/CSC/COO/BSR/SELL/LIL/DIA 零拷贝视图与源数组修改反射；行切片/转置/置换及其组合；workspace 分块转换、零拷贝 CSR 恒等转换、转换复用；矩形/零列/空矩阵；畸形/越界/非有限拒绝；固定种子随机矩阵多格式与变换一致性。
- `test/arch_a1_backend_test.mbt`：能力探测与实际功能探针/目标边界一致；PortableScalarBackend 六操作与校验；路由自动/仅 Portable/阈值/对齐/不支持/报错/不一致回退与注入正确候选成功路径；根门面重导出与旧 solver adapter 兼容。

回归基线：native/wasm 457/457、`moon test test --target native` 453/453、wasm-gc/js 443/443、native release 457/457；`moon fmt --check`、`moon check --target all --deny-warn`、harness 130/130、mutation 70/70、prove 4 valid、既有性能报告与 A0 报告 `--check` 均保持通过。

## 7. 复现命令

```bash
moon fmt --check
moon check --target all --deny-warn
moon test test --target native
moon test --target native
moon test --target native --release
moon test --target all
moon run harness/runner --target native -- --scale=small
moon run harness/runner --target native -- --scale=medium
python tools/mutate.py --dry-run
python tools/render_performance_report.py --check
python tools/render_arch_a0_report.py --check
```
