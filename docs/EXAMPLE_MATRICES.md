# 可复用示例矩阵与教学用例

`src/algebra/example_matrices.mbt` 提供六个小尺寸、确定性、可在测试与文档中直接复用的 `SparseMatrix[Double]` 示例矩阵。所有矩阵都在 MoonBit `.mbt` 中通过 `@core.from_dense` 构造，并由根门面 `lib.mbt` 重导出。

- 单个构造函数返回对应的 `SparseMatrix[Double]`；
- `example_matrix_catalog()` 返回 `Array[ExampleMatrix]`，其中 `ExampleMatrix { name, purpose, matrix }` 给出稳定名称、功能说明与矩阵实例；
- 每个例子都对应明确的数学类别与验证场景，避免在测试中重复拼装小矩阵。

## 示例清单

| 名称 | 构造函数 | 形状 / nnz | 结构 | 对应功能与验证场景 |
| :--- | :--- | :--- | :--- | :--- |
| `spd_3x3` | `example_spd_matrix()` | 3×3 / 7 | 对称正定、严格对角占优 | `numeric_cholesky` / `cholesky_solve`、PCG、三值 SPD 诊断、`numerical_health_report`、JSON/CSV/结果导出 |
| `symmetric_indefinite_3x3` | `example_symmetric_indefinite_matrix()` | 3×3 / 7 | 对称不定（负对角元） | Cholesky 拒绝、`ldlt_factor` / `ldlt_solve`、GMRES、非 SPD 诊断与健康报告 |
| `nonsymmetric_3x3` | `example_nonsymmetric_matrix()` | 3×3 / 7 | 非对称、满结构秩 | GMRES、Arnoldi Ritz 值、`transpose_mul`、通用格式/JSON I/O 与结果导出 |
| `singular_3x3` | `example_singular_matrix()` | 3×3 / 2 | `diag(1,1,0)`，结构秩 2 | `structural_rank` / `is_structurally_singular` 前置门禁、`solve` 的 `StructuralSingular` 拒绝、健康风险 |
| `rectangular_2x4` | `example_rectangular_matrix()` | 2×4 / 3 | 矩形，含尾随空列（第 3 列） | 显式 `cols`、SELL/CSV/JSON 往返、切片、维度校验 |
| `graph_4x4` | `example_graph_matrix()` | 4×4 / 5 | 对称邻接矩阵：节点 0 自环、路径 0-1-2、孤立节点 3 | `graph_structure_stats`、RCM / 最小度 / 近似最小度排序、`fill_in_analysis`、邻接表互转 |

## 使用示例

```mbt
let spd = example_spd_matrix()
let health = numerical_health_report(spd).unwrap()
assert_eq(health.positive_definite_label, "positive_definite")

let b = spmv(spd, [1.0, 2.0, 3.0]).unwrap()
let x = cholesky_solve(spd, b).unwrap()
assert_true((x[0] - 1.0).abs() < 1.0e-10)

let catalog = example_matrix_catalog()
assert_eq(catalog.length(), 6)
for entry in catalog {
  assert_true(entry.purpose.length() > 0)
}
```

## 与其他文档的关系

- 公开 API 语义、参数、公式与求解器适用边界见 [`API_REFERENCE.md`](API_REFERENCE.md)；
- 根门面重导出与错误约定见 [`API_CONVENTIONS.md`](API_CONVENTIONS.md)；
- 示例矩阵在测试中的覆盖见 `test/f5_io_export_examples_test.mbt`。
