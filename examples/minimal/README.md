# 无外部泛型依赖的最小可用示例

本示例只依赖根门面 `lib.mbt` 的重导出与 MoonBit rc3 本地算术层，不依赖任何外部泛型生态。它演示一条最小闭环：

1. `from_dense_checked` 构造 CSR；
2. `to_coo_checked` / `from_coo_checked` 做 CSR ↔ COO 转换，并直接构造 `CooMatrix`；
3. `spmv` 计算矩阵向量乘积；
4. `quick_solve` 求解 3×3 SPD 方程；
5. 对 `from_dense_checked` / `spmv` 的 `DimensionMismatch` 做显式 `Result` 错误处理。

## 运行

在仓库根目录执行：

```bash
moon run examples/minimal --target native
```

可选检查：

```bash
moon check examples/minimal --target all --deny-warn
moon run examples/minimal --target wasm
```

## 预期输出

实际运行输出应为：

```text
csr nnz = 7, coo nnz = 7
spmv = [3, 0, 3]
direct COO spmv = [3, 0, 3]
quick_solve = [0.2222222222222222, 0.1111111111111111, 1.4444444444444444]
expected error: DimensionMismatch
expected error: DimensionMismatch (spmv)
```

如果修改了示例输入，请以 `moon run examples/minimal --target native` 的真实输出为准更新本节，不要手写估算结果。
