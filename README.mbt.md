# moonbit-sparse-math

一个面向数据科学的稀疏矩阵与数值诊断库。

更多文档见 [公开 API 参考与数学说明](docs/API_REFERENCE.md)、[API 命名与错误语义约定](docs/API_CONVENTIONS.md)、[新算子基准与复杂度](docs/NEW_OPERATOR_BENCHMARKS.md)、[示例矩阵](docs/EXAMPLE_MATRICES.md) 与 [性能报告](docs/PERFORMANCE_REPORT.md)。

```mbt check
test "demo" {
  let dense_data = [
    [4.0, 1.0, 0.0],
    [1.0, 3.0, 1.0],
    [0.0, 1.0, 2.0]
  ]
  let csr = from_dense(dense_data, 0.0)
  let is_safe = is_diagonally_dominant(csr)
  let inflow = [10.0, 20.0, 30.0]
  let prediction = spmv(csr, inflow).unwrap()
  assert_eq(is_safe, true)
  assert_eq(prediction, [60.0, 100.0, 80.0])
}```
