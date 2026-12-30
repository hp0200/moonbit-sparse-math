# Sell-C-σ 矩形矩阵存储与 SpMV 用法

`SellMatrix` 同时支持方阵与矩形矩阵，公开函数签名与方阵用法保持兼容。本文说明矩形存储的逻辑列口径、`csr_to_sell` / `csr_to_sell_checked` 转换以及标量 / SIMD SpMV 的输入校验规则。

## 存储结构与逻辑列

`SellMatrix` 保存：

- `rows`：逻辑行数。
- `sigma`：每块行数（C-σ 中的 σ）。
- `values` / `col_indices`：按行非零数降序排列后的分块 slice-major 数组，块内位置为 `slice_offsets[block] + slice * sigma + lane`。
- `row_lengths` / `row_permutation` / `inverse_permutation`：排序后各行有效长度与行置换。
- `slice_lengths` / `slice_offsets`：每个块的切片长度与起始偏移。

和 `SparseMatrix` 一样，`SellMatrix` 不额外保存 `cols` 字段；**逻辑列跨度等价地由已存储列索引推断**为 `max(col_indices) + 1`（无存储项时为 `0`）。块尾部 padding 的值为 `0.0`、列索引为 `0`，不会扩大列跨度。由于尾部完全为空的列在稀疏存储中不可见，这一口径与 CSR 的 `cols(csr)` / `spmv` 一致。

## CSR 转换

`csr_to_sell(csr, sigma)` 与 `csr_to_sell_checked(csr, sigma)` 接受方形和矩形 CSR：

- 行数取自 `csr.row_ptr.length() - 1`，列索引原样保留，因此 `rows > cols` 与 `rows < cols` 都可转换。
- 转换按行非零数降序稳定排序（长度相同保持原始行号升序），每 `sigma` 行组成一块，不足 `sigma` 行或行长不足块最大切片长度时用 `0.0` / 列 `0` 补齐。
- `sigma <= 0` 或 CSR 结构非法时：`csr_to_sell` 返回行为空的退化 `SellMatrix`；`csr_to_sell_checked` 返回 `Err(DimensionMismatch)`。合法输入的 checked 结果与 unchecked 完全一致。
- 根包 `lib.mbt` 已重导出 `SellMatrix`、`csr_to_sell`、`csr_to_sell_checked`、`spmv_sell_scalar` 与 `spmv_sell_simd`，无需新增导入别名。

## 标量 / SIMD SpMV 的输入长度契约

`spmv_sell_scalar(sell, x)` 与 `spmv_sell_simd(sell, x)` 返回原始行序的结果向量，长度为 `sell.rows`。输入向量 `x` 的长度按以下规则校验（与 CSR `spmv` 的 `spmv_input_valid` 一致）：

1. `x.length() == sell.rows`：保留方阵 / 通用快路径；随后逐项检查实际参与计算的列索引满足 `0 <= col < x.length()`。
2. 否则要求 `x.length() > 0` 且 `x.length() == max(sell.col_indices) + 1`，即匹配已存储列跨度；所有列索引必须非负且小于 `x.length()`。
3. 其他长度、`sigma <= 0`、行/布局数组长度不一致、负行长度、越界切片或非法列索引均返回空数组 `[]`，不 panic。

`sigma == 2` 时 `spmv_sell_simd` 使用 `f64x2` 对完整两行块做 slice-major 乘加，最后一个不完整块以及 `sigma != 2` 的情况回退到 `spmv_sell_scalar`；矩形矩阵同样适用。填充行的 padding 条目由 `row_lengths` 跳过，不参与计算。

## 使用示例

行数大于列数（3×2）：

```mbt
let a = from_dense(
  [
    [1.0, 2.0],
    [0.0, 3.0],
    [4.0, 0.0],
  ],
  0.0,
)
let sell = csr_to_sell(a, 2)
let x = [1.5, -2.0]
let y_scalar = spmv_sell_scalar(sell, x)
let y_simd = spmv_sell_simd(sell, x)
assert_eq(y_scalar, [-2.5, -6.0, 6.0])
assert_eq(y_simd, [-2.5, -6.0, 6.0])
```

行数小于列数（2×5）：

```mbt
let b = from_dense(
  [
    [1.0, 0.0, 2.0, 0.0, 3.0],
    [0.0, 4.0, 0.0, 5.0, 0.0],
  ],
  0.0,
)
let sell = csr_to_sell(b, 2)
let y = spmv_sell_simd(sell, [1.0, -1.0, 2.0, 0.5, -2.0])
```

需要显式错误处理时使用 checked 转换：

```mbt
match csr_to_sell_checked(csr, 2) {
  Ok(sell) => {
    let y = spmv_sell_simd(sell, x)
    // y.length() == sell.rows；非法输入长度返回 []
  }
  Err(DimensionMismatch) => {
    // CSR 结构非法或 sigma <= 0
  }
}
```

## 边界说明

- 空矩阵（0 行、0 列）转换为 `rows == 0` 的 `SellMatrix`，`spmv_sell_*` 接受空向量 `x` 并返回空结果。
- 含空行的矩形矩阵按行长度排序后，空行排在末尾并以 `row_lengths == 0` 跳过，输出仍恢复原始行序。
- 显式存储的 `0.0` 会按普通非零槽位保留并参与转换布局；SpMV 结果与 CSR 等价。
- 若 `x.length() == rows` 恰好也等于逻辑列数（方阵或行列数相等的特殊矩形），走快路径；其余矩形输入必须让 `x` 长度匹配已存储列跨度。
