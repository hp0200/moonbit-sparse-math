# 公开 API 参考与数学说明

本文整理本库公开 API 的用途、参数、前提假设、返回错误与参考公式，并说明复杂求解器的适用边界。命名、根门面与 `SparseError` 约定见 [`API_CONVENTIONS.md`](API_CONVENTIONS.md)，真实矩阵性能实证见 [`PERFORMANCE_REPORT.md`](PERFORMANCE_REPORT.md)，F1/F2 新算子小规模基准与复杂度记录见 [`NEW_OPERATOR_BENCHMARKS.md`](NEW_OPERATOR_BENCHMARKS.md)，可复用示例矩阵见 [`EXAMPLE_MATRICES.md`](EXAMPLE_MATRICES.md)。

## 1. 统一约定

- **显式逻辑列数**：`SparseMatrix` / `BSRMatrix` / `SellMatrix` / `LILMatrix` / `DIAMatrix` 均保存显式 `cols`（或由此派生并校验），尾随空列、全零列、0 列与矩形形状都会保留；列数不从最大列索引推断。
- **checked/Result 口径**：新增 I/O、导出与格式接口以 `Result[T, SparseError]` 返回结构化错误，不 panic、不写半成品文件。
- **存储语义**：除非函数说明另有约定，不同转换/算子保留显式 `cols`；需要规范化时按“合并重复坐标、剔除精确零、列索引排序”处理。
- **有限数值**：数值求解、导出与条件数/健康诊断拒绝 `NaN` / `Inf`，对应 `NumericalBreakdown`。

| 错误变体 | 典型触发场景 |
| :--- | :--- |
| `DimensionMismatch` | 畸形 CSR/JSON 结构、显式 `cols` 不一致、维度/长度/置换不匹配、非法参数形状 |
| `NumericalBreakdown` | 非有限数值、非法容差/迭代预算、零/负主元、数值 breakdown、文件 I/O 失败 |
| `NotConverged` | 给定迭代预算内未满足收敛阈值或 Krylov 基不足 |
| `StructuralSingular` | Hopcroft-Karp 结构秩不足或求解前置门禁拒绝 |

## 2. 存储、转换与 I/O

| API | 用途与前提 | 错误 |
| :--- | :--- | :--- |
| `from_dense` / `from_dense_checked` | 稠密二维数组转 CSR；checked 要求各行等长 | checked 行长不一致 `DimensionMismatch` |
| `from_coo` / `from_coo_checked`、`from_csr_checked` | 构造 CSR；后者直接校验原始数组与显式 `cols` | 畸形存储/列越界 `DimensionMismatch` |
| `to_dense` / `to_dense_checked`、`to_coo` / `to_coo_checked`、`transpose` / `transpose_checked` | 格式转换/转置；保留显式 `cols` | checked 畸形输入 `DimensionMismatch` |
| `csr_to_csc(_checked)`、`csc_to_csr(_checked)`、`csc_to_coo(_checked)`、`coo_to_csc(_checked)`、`csr_to_bsr(_checked)`、`bsr_to_csr(_checked)`、`csr_to_sell(_checked)`、`sell_to_csr(_checked)`、`csr_to_lil(_checked)`、`lil_to_csr(_checked)`、`csr_to_dia(_checked)`、`dia_to_csr(_checked)` | 各格式闭环转换；checked 入口校验布局、维度、置换与列边界；LIL 保留行内顺序/重复/零，DIA 校验偏移唯一性与范围、重复求和去零 | 非法布局/参数/非有限值对应 `DimensionMismatch` / `NumericalBreakdown` |
| `read_mtx` / `write_mtx` | Matrix Market real coordinate `general`/`symmetric` 读写；`read_mtx` 兼容返回 `Result[..., String]` | 文件格式/越界/IO 错误返回 `Err(String)` |
| `read_csv_matrix` / `write_csv_matrix` | 稠密 CSV 读（逗号/分号/空白、`#`/`%` 注释、空单元格）与写（稠密逗号分隔） | 畸形/非有限/IO：`DimensionMismatch` 或 `NumericalBreakdown` |
| `csr_to_json` / `csr_from_json` | CSR JSON 文本导出/导入，字段固定为 `rows`、`cols`、`row_ptr`、`col_indices`、`values` | 畸形 JSON/结构/列数 `DimensionMismatch`；非有限值 `NumericalBreakdown` |
| `read_csr_json` / `write_csr_json` | CSR JSON 文件读写；写入前先完成校验与序列化 | 同上；文件 I/O 失败 `NumericalBreakdown` |

### CSR JSON 格式（F5-1）

```json
{"rows":2,"cols":4,"row_ptr":[0,2,3],"col_indices":[0,2,1],"values":[1.5,-2.0,3.0]}
```

- `rows = row_ptr.length() - 1` 必须与 JSON 的 `rows` 一致；`cols` 是显式逻辑列数，允许 `0`、尾随空列和矩形形状。
- 与 Matrix Market/CSV 不同，CSR JSON 保持原始 CSR 存储顺序、重复坐标与显式零，专门用于无损往返；导入时要求 `row_ptr` 首项为 `0`、单调、末项等于 `values.length()`，`col_indices` 落在 `0..<cols`，`values` 为有限数。
- 读取兼容任意空白与键顺序；多余字段忽略，缺失或类型错误字段返回 `DimensionMismatch`；数值溢出（如 `1e400`）返回 `NumericalBreakdown`。
- 文件 I/O（`read_csr_json` / `write_csr_json`）仅在 `native` / `wasm` 目标可用；其他目标文本级 `csr_to_json` / `csr_from_json` 仍可用。

## 3. F1 / F2 构造器、范数与稀疏算子

### 构造器与摘要

- `identity_matrix(_checked)`、`diagonal_matrix(_checked)`、`banded_matrix(_checked)`、`from_index_fn(_checked)`：非法尺寸/容量/阈值返回 `DimensionMismatch` 或 `NumericalBreakdown`，unchecked 版本不 panic。
- `random_sparse_matrix(rows, cols, nnz, seed)` / `random_sparse_matrix_with_density`：固定种子确定性生成互异坐标与非零整数值；非法尺寸/密度返回对应错误。
- `matrix_dimensions`、`matrix_nnz`、`matrix_density`、`matrix_sparsity`、`row_nnz`、`max_row_nnz`、`empty_rows`、`empty_columns`、`matrix_summary`：基于显式 `cols` 与存储非零项计数；畸形 CSR 返回 `DimensionMismatch`。

### 范数公式（F1）

对向量 $x \in \mathbb{R}^n$ 与矩阵 $A \in \mathbb{R}^{m\times n}$：

- $\|x\|_1=\sum_i |x_i|$：`vector_l1_norm`，$O(n)$。
- $\|x\|_2=\sqrt{\sum_i x_i^2}$：`vector_l2_norm`，$O(n)$。
- $\|x\|_\infty=\max_i |x_i|$：`vector_infinity_norm`，$O(n)$。
- $\|A\|_F=\sqrt{\sum_{i,j} A_{ij}^2}$（按存储值）：`matrix_frobenius_norm`，$O(\mathrm{nnz})$。
- $\|A\|_\infty=\max_i \sum_j |A_{ij}|$：`matrix_infinity_norm`，$O(m+\mathrm{nnz})$。
- $\max_{i,j}|A_{ij}|$：`matrix_max_abs_element`，$O(\mathrm{nnz})$。

非有限输入或中间溢出返回 `NumericalBreakdown`；空向量/空矩阵范数为 `0.0`。

### 模式集合运算（F1）

`pattern_union(a, b, keep_values)`、`pattern_intersection(a, b, keep_values)`、`pattern_difference(a, b, keep_values)` 先规范化两侧（合并重复坐标、剔除精确零），再按非零位置做集合运算：

- 并集：$\mathrm{supp}(A)\cup\mathrm{supp}(B)$；
- 交集：$\mathrm{supp}(A)\cap\mathrm{supp}(B)$；
- 差集：$\mathrm{supp}(A)\setminus\mathrm{supp}(B)$。

`keep_values = true` 时保留左值（并集右侧独有位置保留右值），否则写入 `1`。行数或显式 `cols` 不一致、畸形 CSR 返回 `DimensionMismatch`。实现为规范化后的逐行归并，时间与输入非零数线性相关（另加规范化排序开销）。

### F2 稀疏算子

| API | 语义 / 参数前提 | 错误 |
| :--- | :--- | :--- |
| `transpose_mul(a, x)` | 计算 $y=A^T x$；`x.length == rows(a)`，结果长度 `a.cols` | 畸形/长度不符 `DimensionMismatch` |
| `transpose_ata_mul(a, x)` | 计算 $y=A^T A x$；`x.length == a.cols` | 同上 |
| `kronecker_product(a, b)` | $C=A\otimes B$：形状 $(m_A m_B)\times(n_A n_B)$，$C_{i_A m_B+i_B,\,j_A n_B+j_B}=A_{i_A j_A}B_{i_B j_B}$；输入先规范化，输出行主序、列有序并省略精确零；复杂度 $O(\mathrm{nnz}_A\cdot\mathrm{nnz}_B)$ 加输出初始化 | 维度乘积溢出/畸形 `DimensionMismatch` |
| `block_diagonal(blocks)` | 按输入顺序组装块对角矩阵，返回矩阵与 `BlockDiagonalEntry` 偏移/维度；保留矩形/空/0 列块 | 畸形块/总维度溢出 `DimensionMismatch` |
| `elementwise_div(a, b)` | 在规范化非零支持交集上计算 $A_{ij}/B_{ij}$，仅一侧存在的位置过滤跳过；分母零不执行除法 | 形状/`cols` 不一致或畸形 `DimensionMismatch` |
| `sparse_lower_triangular_solve` / `sparse_upper_triangular_solve` | 前代/回代求解三角系统；要求方阵、右端长度匹配、规范化后仅下/上三角、对角非零；对角可为任意非零有限值 | 形状/结构 `DimensionMismatch`；非有限/零主元 `NumericalBreakdown` |
| `slice_matrix` / `slice_matrix_with_map` | 半开范围切片 `[row_start,row_end) × [col_start,col_end)`；越界/负范围 `DimensionMismatch`；保留显式 `cols=col_end-col_start` | 范围/畸形 `DimensionMismatch` |
| `submatrix_by_indices` / `submatrix_by_indices_with_map` | 按显式行列索引集抽取，允许重复索引，输出 `cols=col_indices.length` | 索引越界/畸形 `DimensionMismatch` |
| `bool_spgemm(_checked)` | Bool 半环：`AND` 乘、`OR` 加；输出仅存 `true`，列索引升序去重；支持显式 `cols`/矩形/空矩阵 | 畸形/内维不匹配 `DimensionMismatch` |
| `minplus_spgemm(_checked)` | MinPlus 半环：`+` 乘、`min` 加；`+∞` 用无存储项隐式表示；有限 `0.0` 保留，非有限输入 `NumericalBreakdown`，非有限候选省略且输出不含 `NaN`/无穷 | 畸形/内维 `DimensionMismatch`；`NaN`/`±∞` 输入 `NumericalBreakdown` |
| `pagerank(_checked)` / `pagerank_with_initial` / `pagerank_with_report` | 幂迭代 PageRank：CSR `graph[i,j]` 为 `j -> i` 权重并按列归一化；悬挂列均匀分配；`0<d<1`、容差/迭代/初值校验；残差历史 L1 差值；`PageRankReport` 包含排名、迭代次数、收敛/失败原因与残差历史 | 畸形/非方/维度 `DimensionMismatch`；负/非有限权重及非法参数 `NumericalBreakdown`；未收敛 `NotConverged`（报告可检查） |
| `spmv_lil` / `spmv_dia` | LIL/DIA 真实布局 SpMV，校验 `x.length == cols`、有限值与乘积/累加有限性 | 结构/长度 `DimensionMismatch`；非有限/溢出 `NumericalBreakdown` |

## 4. 求解器、预条件器与特征值

### 直接法与迭代法适用边界

| 方法 / API | 数学前提 | 公式 / 更新 | 明确边界 |
| :--- | :--- | :--- | :--- |
| `cg_solve` | 对称正定 $A$（SPD） | $r_0=b-Ax_0$，$\alpha_k=r_k^Tr_k/p_k^TAp_k$，$\beta_k=r_{k+1}^Tr_{k+1}/r_k^Tr_k$ | 非 SPD 可能 curvature 失败；结构奇异前置拒绝；未收敛/breakdown 返回 `NumericalBreakdown` |
| `pcg_solve_typed*` / `pcg_solve*` | SPD 方阵；默认 Jacobi 预条件 | $z_k=M^{-1}r_k$，$p_k=z_k+\beta_kp_{k-1}$，收敛阈值 $\|r_k\|_2^2\le \mathrm{tol}^2\max(\|b\|_2^2,1)$ | 非法容差/预算 `NumericalBreakdown`，维度 `DimensionMismatch`，结构奇异 `StructuralSingular`，预算耗尽 `NotConverged` |
| `pcg_solve_with_report` / `pcg_solve_typed_with_report` | 同上，`P` 需实现 `Preconditioner` 与 `PreconditionerInfo` | 记录 `method_used`、`failure_reason`、残差历史与 `elapsed_ms` | 不因失败 panic；报告字段为数值/字符串/数组/枚举选项 |
| `gmres_solve` / `gmres_solve_with_callback` | 任意非奇异方阵；非对称与对称不定主路径 | 重启 Arnoldi 正交化 + Givens QR 最小残差，相对残差阈值 | `restart <= 0` 等非法参数 `NumericalBreakdown`；预算耗尽 `NotConverged`；结构奇异 `StructuralSingular` |
| `fgmres_solve*` | 任意非奇异方阵；支持可变预条件器 | 灵活 GMRES(m) 保留 `V_m` 与 `Z_m=M_k^{-1}V_m`，双遍 MGS、Givens、重启与 true residual 检查 | 非法参数/分解/非有限 `NumericalBreakdown`；预算耗尽 `NotConverged` |
| `minres_solve*` | 对称（可不定）方阵 | Lanczos 三对角 + Givens/QR，支持 `x0`、零 RHS/空矩阵 | 非对称/零主元/非有限 `NumericalBreakdown`；非收敛 `NotConverged` |
| `lsqr_solve*` | 矩形或方阵最小二乘 `min ||Ax-b||_2` | Paige-Saunders Golub-Kahan 双对角化，支持 `x0`；不构造 `A^T A` | 畸形/维度 `DimensionMismatch`；非有限/维度问题 `NumericalBreakdown`；非收敛 `NotConverged` |
| `tfqmr_solve*` | 非对称/一般方阵 | Freund TFQMR 奇偶步递推与准残差更新 | breakdown/非有限 `NumericalBreakdown`；预算耗尽 `NotConverged` |
| `bicgstab_solve*` | 非对称/一般方阵 | BiCGSTAB 双正交 $\alpha_k$ 与稳定化 $\omega_k$ 更新 | breakdown/非有限 `NumericalBreakdown`；预算耗尽 `NotConverged`；返回前以真实残差校验，不静默 NaN |
| `numeric_cholesky` / `cholesky_solve` | 实对称正定方阵 | $PAP^T=LL^T$（可选 `ordered`/`permutation`） | 非 SPD/零或负主元/非有限 `NumericalBreakdown`；维度/置换/显式 `cols` 错误 `DimensionMismatch`；结构奇异 `StructuralSingular` |
| `symbolic_cholesky` | 结构合法的方阵模式 | 计算下三角 Cholesky 结构（含 fill-in），不执行数值分解 | 支持 `ordered? = false`（确定性最小度）与显式 `permutation?`（优先于 `ordered`，`perm[new]=old`） |
| `ldlt_factor` / `ldlt_solve` | 对称（可不定）方阵 | $PAP^T=LDL^T$，支持 1×1 / 2×2 块主元 | 非对称/奇异零主元/非有限 `NumericalBreakdown`；维度 `DimensionMismatch` |
| `sparse_lu_factor` / `sparse_lu_solve*` / `sparse_lu_refine` | 任意非奇异方阵 | Gilbert-Peierls 左看稀疏 LU + 部分主元；支持转置求解、多 RHS、残差校正迭代精化；仅存稀疏 L/U，无 dense n×n | 畸形/维度 `DimensionMismatch`；零主元/奇异/非有限 `NumericalBreakdown`；结构问题 `StructuralSingular` |
| `solve` / `quick_solve` | 任意方阵 | 结构奇异检查；`n <= 128` 且 SPD -> Cholesky，否则 SPD -> Jacobi PCG；非 SPD 或 `Undecidable` -> GMRES | `Undecidable` 绝不进入 Cholesky；`quick_solve` 返回 `Result[Array[Double], SparseError]` |

### 预条件器

- `IdentityPreconditioner`：$M^{-1}=I$。
- `JacobiPreconditioner::from_matrix(a)`：$M^{-1}=\mathrm{diag}(a)^{-1}$；要求方阵、有限、非零对角。
- `SSORPreconditioner::from_matrix(a, omega)`：$0<\omega<2$，执行 $(D+\omega L)y=r$、$z=Dy$、$(D+\omega U)x=z$，返回 $\omega(2-\omega)x$；非方阵/非零对角/参数错误按 `SparseError` 返回。
- `ILU0Preconditioner::from_matrix(a)`：按输入稀疏模式零填充不完全 LU，缺失对角/零主元/非有限返回 `NumericalBreakdown`。
- `ILUTPreconditioner::from_matrix(a, p, tau)`：ILUT(p, τ) 行内稀疏消元后按阈值 τ 与每行最大 p 项丢弃，稀疏 L/U 存储并前代/回代应用。
- `IC0Preconditioner::from_matrix(a)`：要求对称正定且存在对角，按输入下三角模式执行零填充不完全 Cholesky $LL^T$，稀疏前代/回代应用，不构造稠密分解。
- `BlockJacobiPreconditioner::from_matrix(a, block_size)`：按块内 dense partial-pivot LU 直接求解，校验块大小、奇异块/非有限/畸形。
- `PolynomialPreconditioner::from_matrix(a, degree)` / `from_matrix_with_scale(a, degree, omega)`：Neumann 多项式 $\omega\sum_{j=0}^{d}(I-\omega A)^j r$，校验 degree/omega/零矩阵/畸形。
- `PreconditionerInfo::name` / `preconditioner_name`：统一返回 `Identity` / `Jacobi` / `ILU(0)` / `ILUT` / `SSOR` / `IC(0)` / `BlockJacobi` / `Polynomial`。

### 特征值

- `lanczos_eigen` / `lanczos_eigen_with_options`：仅适用于实对称矩阵（非对称输入返回 `NumericalBreakdown`），全重正交 Lanczos + 可选 deflation；返回按模块降序的特征对及显式残差 $\|Ax-\lambda x\|_2$。`k<=0`、非法 tol/迭代预算 `NumericalBreakdown`；`k>n`/空矩阵 `DimensionMismatch`。
- `arnoldi_eigen` / `arnoldi_eigen_with_residuals`：面向非对称矩阵，构建 Arnoldi 基并对上 Hessenberg 投影做复位移 QR，得到 Ritz 值；`ArnoldiRitzValue.residual_norm` 是显式 Ritz 残差诊断，**不是**特征值误差保证上界（尤其亏损/高度非正规矩阵），本库不提供额外误差保证 API。
- `lanczos_eigen_selected` / `arnoldi_eigen_selected` 与 `select_*`：按 `EigenvalueTarget`（`LargestAlgebraic`、`SmallestAlgebraic`、`LargestMagnitude`、`SmallestMagnitude`）选择 `k` 个结果；直接入口先取完整投影谱再选择，Krylov 基不足时按底层返回 `NotConverged`。
- `eigenpair_residual_norm`：显式计算 $\|Ax-\lambda x\|_2$（方阵、有限、向量长度匹配）；`EigenResidualSummary` 对空/非有限样本标记 `available=false`、`status="unavailable"`，数值字段为 `None`，并附带残差非误差保证说明。
- `shift_invert_lanczos_eigen*`：给定有限 shift σ，对 `(A-σI)^{-1}` 做对称 Lanczos；`ShiftInvertSolver::{SparseLU, Cholesky, LDLT}` 预分解一次并复用，或使用显式 solve 回调；返回靠近 σ 的特征对与显式残差/报告；非对称、非有限 σ、奇异 shift/分解失败、非收敛返回明确 `SparseError`。
- `generalized_lanczos_eigen*`：求解 `A x = λ M x`；复用 `is_positive_definite_checked` 三值 SPD 语义校验 `M`，以稀疏 `numeric_cholesky` 白化 `C=L^{-1}AL^{-T}` 并显式检查 `||Ax-λMx||_2`，不假设 `M=I`。
- `restarted_arnoldi_eigen*`：显式重启 Arnoldi（锁定收敛 Ritz 向量、残差更新、`subspace_size`/`max_restarts`、回调/报告）；`real_schur_decomposition(a, tol)` / `real_schur_reorder(a, schur, target, count)` 提供 Householder Hessenberg + Francis 双移位 QR 实 Schur 分解与 1×1/2×2 块重排，输出实/复特征值、正交 Q、残差摘要与缺陷/非正规矩阵边界说明；不虚构误差保证。

## 5. 诊断、图统计、填充度与排序

- **对称性** `is_symmetric`：方阵且相对容差 `1e-12 * max|a|` 下镜像一致（重复坐标按行顺序累加，显式零忽略）。
- **三值正定性** `is_positive_definite_checked`：返回 `PositiveDefinite` / `NotPositiveDefinite` / `Undecidable`。
  - $n\le 128$：稠密 Cholesky 诊断；主元在相对容差内为 `Undecidable`，非正主元为 `NotPositiveDefinite`；
  - $n>128$：保守稀疏充分条件——对称、正对角、严格行对角占优（Gershgorin 定理保证 SPD）才返回 `PositiveDefinite`，否则除确定非正对角外为 `Undecidable`。
  - `is_positive_definite` 仅为兼容谓词：仅 `Ok(PositiveDefinite)` 返回 `true`，其余（含 `Undecidable`）保守返回 `false`。
- **严格对角占优** `is_diagonally_dominant`：每行 $|a_{ii}|>\sum_{j\ne i}|a_{ij}|$。
- **条件数估计** `estimate_condition_number` / `estimate_conditioning`：通过 $A^TA$ 上幂迭代估计 $\kappa_2(A)=\sigma_{\max}/\sigma_{\min}$；对角矩阵使用精确对角比值；奇异/非方阵/迭代失败返回 `Err(String)`，`estimate_conditioning` 映射为 `Good`（$\le 10^2$）/`Moderate`（$\le 10^8$）/`Ill-conditioned (Warning)`/`Unknown (Warning)`。
- **结构秩** `structural_rank(_checked)` / `is_structurally_singular(_checked)`：行列二分图最大匹配（Hopcroft-Karp），只看非零模式；不判断数值秩。
- **图结构统计** `graph_structure_stats`：归一化有向邻接表（重复边合并、精确零剔除、目标去重排序）上的出度/入度、度分布、孤立节点、自环，以及按无向边解释的连通分量数/大小；要求有限方阵。
- **填充度分析** `fill_in_analysis(a, ordered?, permutation?)`：仅符号 Cholesky 结构分析，输出 `original_nnz`、`original_lower_nnz`、`factor_nnz`、`fill_nnz`、`fill_ratio = fill_nnz/original_lower_nnz`、`factor_to_matrix_ratio = factor_nnz/original_nnz`（分母为 0 时为 `0.0`）及实际置换。
- **数值健康报告** `numerical_health_report`：聚合对称性、三值正定性及独立 `positive_definite_label`、对角占优、可选条件数估计、结构秩/结构奇异标记与保守 `singularity_risk`（`structural_singular` / `unknown` / `numerical_singularity` / `ill_conditioned` / `low`）；`Undecidable` 绝不写成确定 SPD。
- **重排序**：`rcm_ordering`（Reverse Cuthill-McKee，降低带宽）；`minimum_degree_ordering`（确定性贪心最小度，降低 Cholesky fill）；`approximate_minimum_degree_ordering`（无外部依赖的商图+元素吸收 AMD 风格近似最小度）；`colamd_ordering(_checked)`（COLAMD 风格列近似最小度：列交图/商图 + 强吸收 + 质量消除，矩形按列数排序，畸形/越界 `DimensionMismatch`、非有限值 `NumericalBreakdown`）；`experimental_reordering_comparison` 为显式标注的实验接口，仅对比 natural/RCM/最小度/近似最小度的带宽、归一化 nnz 与符号 Cholesky 预解结构，不保证求解收敛或数值精度。

## 6. 结果导出（F5-2）

`ExportFormat` 支持 `Text`、`Csv`、`Json`。所有文本/文件导出函数返回 `Result[..., SparseError]`；遇到 `NaN`/`Inf`、负残差/计数或非法数组时返回 `NumericalBreakdown`，并且文件写入前先完成校验，失败时不创建或覆盖文件。

| 数据 | 文本/CSV/JSON 序列化 | 文件导出 |
| :--- | :--- | :--- |
| 数值向量（如解向量） | `export_vector(values, format)` | `write_vector_file(path, values, format)` |
| Lanczos 特征对报告 | `export_lanczos_eigenpairs(pairs, format)` | `write_lanczos_eigenpairs_file(path, pairs, format)` |
| Arnoldi Ritz 报告 | `export_arnoldi_ritz_values(reports, format)` | `write_arnoldi_ritz_values_file(path, reports, format)` |
| 专家求解报告 | `export_solver_report(report, format)` | `write_solver_report_file(path, report, format)` |
| 迭代求解报告 | `export_iterative_solver_report(report, format)` | `write_iterative_solver_report_file(path, report, format)` |
| 数值健康报告 | `export_health_report(report, format)` | `write_health_report_file(path, report, format)` |
| 图结构统计 | `export_graph_structure_stats(stats, format)` | `write_graph_structure_stats_file(path, stats, format)` |
| 填充度分析 | `export_fill_analysis(analysis, format)` | `write_fill_analysis_file(path, analysis, format)` |

- 字段名与现有类型字段保持一致：`SolverReport`（`solution/method_used/iterations/residual/diagnostic_msg`）、`IterativeSolverReport`（含 `converged/failure_reason/error/residual_history/preconditioned_residual_history/elapsed_ms` 等全部字段）、`NumericalHealthReport`、`GraphStructureStats`、`FillInAnalysis` 等。
- 文本格式采用 `field=value` 行；CSV 首行为字段表头，数组字段以 `;` 连接并做 RFC 4180 引号转义；JSON 对数组保留数组、对可选条件数缺失输出 `null`、对 `SparseError?` 输出枚举名或 `null`。
- 文件写入仅 `native` / `wasm` 目标可用；`wasm-gc` / `js` 上的 `write_*_file` 返回 `NumericalBreakdown`，字符串导出函数仍可用。

## 7. 示例矩阵（F5-4）

`src/algebra/example_matrices.mbt` 提供六个可复用小矩阵，根门面全部重导出；`example_matrix_catalog()` 返回带稳定名称与用途说明的 `Array[ExampleMatrix]`。详见 [`EXAMPLE_MATRICES.md`](EXAMPLE_MATRICES.md)。

| 名称 | 构造函数 | 主要用途 |
| :--- | :--- | :--- |
| `spd_3x3` | `example_spd_matrix()` | Cholesky/PCG、SPD 诊断、健康报告、JSON/导出 |
| `symmetric_indefinite_3x3` | `example_symmetric_indefinite_matrix()` | LDLT/GMRES、非 SPD 诊断、Cholesky 拒绝 |
| `nonsymmetric_3x3` | `example_nonsymmetric_matrix()` | GMRES、Arnoldi、转置算子与通用 I/O |
| `singular_3x3` | `example_singular_matrix()` | 结构秩/结构奇异门禁与健康风险 |
| `rectangular_2x4` | `example_rectangular_matrix()` | 显式尾随空列、矩形转换/切片/I/O |
| `graph_4x4` | `example_graph_matrix()` | 图结构统计、重排序、填充度分析 |

## 8. 测试与验证入口

- 0.11.0 最终基线：native/wasm（含 release）441/441、`moon test test --target native` 437/437、wasm-gc/js 427/427、Harness small/medium 各 130/130、mutation 70/70、`moon prove` 4 valid（仅 `FixedArray<Int32>` 模型证书）；`moon fmt --check`、`moon check --target all --deny-warn`、`python tools/render_performance_report.py --check` 通过。
- API 命名与根门面约定：[`API_CONVENTIONS.md`](API_CONVENTIONS.md)
- 真实矩阵性能实证：[`PERFORMANCE_REPORT.md`](PERFORMANCE_REPORT.md)
- 新算子小规模基准与复杂度：[`NEW_OPERATOR_BENCHMARKS.md`](NEW_OPERATOR_BENCHMARKS.md)
- 形式化证明边界与 P-01 阻塞记录：[`CONTRACTS.md`](CONTRACTS.md)、[`../docsCONTRACTS.md`](../docsCONTRACTS.md)、[`../VERIFICATION.md`](../VERIFICATION.md)
- 当前 `moon prove src/contracts_proof`（4 goals）仅是 `FixedArray<Int32>` / `Int32` 独立模型证书；C1–C6 为 `Result[..., SparseError]` 运行时合约（`unknown / runtime-only`），不代表生产 CSR、求解器或数值语义已证明。
- P-01 全量生产代码形式化证明已确认被 MoonBit rc3 `moonc-prove` 前端阻塞：前端不支持 `Array`、`Double`、`String`、`Result`、SIMD、FFI，无法在不公理化/不降级前提下完成生产实现精化；`#169` 假全覆盖分支已清理并关闭，不合并。
- Windows `moon prove` 的 `\\?\` verbatim 路径异常保留 `tools/prove_windows.ps1` workaround（`valid: 4 / invalid: 0`，仅验证模型证书；不代表生产证明）。
- 复现命令：`moon check --target all --deny-warn`、`moon fmt --check`、`moon test --target native`、`moon run harness/runner -- --scale=small` 等（见仓库 README）。
