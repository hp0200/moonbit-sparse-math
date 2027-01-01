# Sell-C-σ 矩形矩阵存储与 SpMV 用法

`SellMatrix` 同时支持方阵与矩形矩阵，公开函数签名与方阵用法保持兼容。本文说明矩形存储的逻辑列口径、`csr_to_sell` / `csr_to_sell_checked` 转换以及标量 / SIMD SpMV 的输入校验规则。

## 存储结构与逻辑列

`SellMatrix` 保存：

- `rows`：逻辑行数。
- `cols`：显式逻辑列数，包含尾随空列、全零列、0 列与矩形列宽。
- `sigma`：每块行数（C-σ 中的 σ）。
- `values` / `col_indices`：按行非零数降序排列后的分块 slice-major 数组，块内位置为 `slice_offsets[block] + slice * sigma + lane`。
- `row_lengths` / `row_permutation` / `inverse_permutation`：排序后各行有效长度与行置换。
- `slice_lengths` / `slice_offsets`：每个块的切片长度与起始偏移。

`SellMatrix` 与 `SparseMatrix` 一样显式保存 `cols` 字段，`csr_to_sell` 从 `csr.cols` 直接复制逻辑列数，不再由已存储列索引推断。块尾部 padding 的值为 `0.0`、列索引为 `0`，不属于逻辑列，也不影响 `cols`。因此尾随空列、全零列、0 列与空矩阵的列宽在 CSR ↔ SELL 转换中保持一致。

## CSR 转换

`csr_to_sell(csr, sigma)` 与 `csr_to_sell_checked(csr, sigma)` 接受方形和矩形 CSR：

- 行数取自 `csr.row_ptr.length() - 1`，列数显式取自 `csr.cols`，列索引原样保留，因此 `rows > cols` 与 `rows < cols` 都可转换。
- 转换按行非零数降序稳定排序（长度相同保持原始行号升序），每 `sigma` 行组成一块，不足 `sigma` 行或行长不足块最大切片长度时用 `0.0` / 列 `0` 补齐。
- `sigma <= 0` 或 CSR 结构非法时：`csr_to_sell` 返回行为空的退化 `SellMatrix`；`csr_to_sell_checked` 返回 `Err(DimensionMismatch)`。合法输入的 checked 结果与 unchecked 完全一致。
- 根包 `lib.mbt` 已重导出 `SellMatrix`、`csr_to_sell`、`csr_to_sell_checked`、`sell_to_csr`、`sell_to_csr_checked`、`spmv_sell_scalar` 与 `spmv_sell_simd`，无需新增导入别名。

## SELL 反向转换回 CSR

`sell_to_csr(sell)` 与 `sell_to_csr_checked(sell)` 将 SELL 布局还原为原始行序的 CSR：

- 按 `inverse_permutation` 恢复每个原始行的位置，按 `row_lengths` 跳过块 padding 条目，因此数值、列索引顺序、重复/显式零存储语义均与 `csr_to_sell` 的输入保持往返一致。
- 输出 CSR 的 `row_ptr` 长度覆盖 `sell.rows`（包括尾随空行），`cols` 直接复制 `sell.cols`，保留矩形形状、尾随空列、全零列、0 列矩阵与空矩阵。
- `sell_to_csr_checked` 校验 `sigma > 0`、`rows/cols >= 0`、行元数据长度、`ceil(rows / sigma)` 块数、`slice_offsets` 单调且与 `slice_length * sigma` 一致、置换/逆置换一致性、`row_lengths` 不超过切片长度，以及所有实际输出列索引位于 `0..<cols`；非法布局返回 `Err(DimensionMismatch)`。
- 未校验的 `sell_to_csr` 遇到非法布局返回空 CSR（`row_ptr == [0]`、`cols == 0`），不 panic；合法输入与 checked 结果一致。

CSR / CSC / COO / BSR / SELL 由此通过 CSR 中心节点构成转换闭环，各格式往返均保留显式 `cols` 与矩形/尾随空列/零列形状。

## 标量 / SIMD SpMV 的输入长度契约

`spmv_sell_scalar(sell, x)` 与 `spmv_sell_simd(sell, x)` 返回原始行序的结果向量，长度为 `sell.rows`。输入向量 `x` 的长度必须等于显式逻辑列数 `sell.cols`（与 CSR `spmv` 基于 `csr.cols` 的校验一致）：

1. `x.length() != sell.cols`、`sell.cols < 0`、`sigma <= 0`、行/布局数组长度不一致时返回空数组 `[]`。
2. 长度匹配后，实际参与计算的列索引必须满足 `0 <= col < sell.cols`；负列索引、越界切片、负行长度或布局不一致均返回空数组 `[]`，不 panic。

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
- 输入 `x` 的长度必须等于 `sell.cols`；方阵与矩形矩阵均按同一显式列数契约校验，不再使用 `x.length() == rows` 兼容分支。
- 反向转换 `sell_to_csr` / `sell_to_csr_checked` 保留 `sell.cols` 与 `sell.rows`，可与其它 CSR 转换 checked 入口组成往返测试。
