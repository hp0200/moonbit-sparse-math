# F1 / F2 新算子小规模基准与复杂度记录

本文记录 F5-3 为 F1/F2 新增算子补充的小规模基准入口与渐近复杂度。基准代码位于 `test/f5_new_operators_benchmark_test.mbt`，已接入仓库现有的 `moon bench` 入口；每个 benchmark test 在调用 `@bench.T::bench` 前先执行手算/对拍正确性断言（“先正确性、后性能”）。

> 本文只记录确定性的输入规模与复杂度口径，不写入任何跨平台通用性能数字。具体耗时由本机 `moon bench` 实测输出决定；真实矩阵的跨实现性能对比与实测环境见 [`PERFORMANCE_REPORT.md`](PERFORMANCE_REPORT.md)，公开 API 语义见 [`API_REFERENCE.md`](API_REFERENCE.md)。

## 复现命令

```bash
# 仅运行 F5 新算子小规模基准（Native release）
moon bench --target native --release test/f5_new_operators_benchmark_test.mbt

# 也可以运行整个 test 包的既有基准
moon bench --target native --release test
```

`moon bench` 会先完成正确性断言，再输出每个 benchmark 的均值/方差与采样区间；本库不设置脆弱的性能阈值，也不把单机观测值当作跨平台保证。

## 基准项与复杂度

| Benchmark 名称 | 算子 | 固定输入规模（确定性） | 时间复杂度口径 | 额外空间 |
| :--- | :--- | :--- | :--- | :--- |
| `f1_matrix_frobenius_norm_128` | `matrix_frobenius_norm` | 128×128 CSR，512 nnz | $O(\mathrm{nnz})$ | $O(1)$ |
| `f1_matrix_infinity_norm_128` | `matrix_infinity_norm` | 同上 | $O(\mathrm{rows}+\mathrm{nnz})$ | $O(1)$ |
| `f1_matrix_max_abs_element_128` | `matrix_max_abs_element` | 同上 | $O(\mathrm{nnz})$ | $O(1)$ |
| `f1_vector_l1_norm_512` | `vector_l1_norm` | 长度 512 向量 | $O(n)$ | $O(1)$ |
| `f1_vector_l2_norm_512` | `vector_l2_norm` | 同上 | $O(n)$ | $O(1)$ |
| `f1_vector_infinity_norm_512` | `vector_infinity_norm` | 同上 | $O(n)$ | $O(1)$ |
| `f1_pattern_union_128x128` | `pattern_union` | 两个 128×128 CSR，各 640 nnz | 规范化开销 + $O(\mathrm{nnz}_A+\mathrm{nnz}_B)$ 逐行归并 | $O(\mathrm{nnz}_{A\cup B})$ 输出 + 规范化副本 |
| `f1_pattern_intersection_128x128` | `pattern_intersection` | 同上 | 同上 | 同上（输出按交集大小） |
| `f1_pattern_difference_128x128` | `pattern_difference` | 同上 | 同上 | 同上（输出按差集大小） |
| `f2_kronecker_product_8x8_x_8x8` | `kronecker_product` | 两个 8×8 CSR，各 20 nnz | $O(\mathrm{nnz}_A\cdot\mathrm{nnz}_B + m_Am_B)$ 加输出初始化 | $O((m_Am_B)(n_An_B))$ 结果的 CSR 存储 |
| `f2_transpose_mul_96x64` | `transpose_mul` | 96×64 CSR，384 nnz，向量长 96 | $O(\mathrm{rows}+\mathrm{nnz})$ | $O(\mathrm{cols})$ 输出 |
| `f2_transpose_ata_mul_96x64` | `transpose_ata_mul` | 同上，向量长 64 | $O(\mathrm{rows}+\mathrm{nnz})$（两次应用） | $O(\mathrm{rows}+\mathrm{cols})$ |
| `f2_elementwise_div_96x64` | `elementwise_div` | 两个 96×64 CSR，各 384 nnz | 规范化开销 + $O(\mathrm{nnz}_A+\mathrm{nnz}_B)$ 归并 | $O(\mathrm{nnz}_{A\cap B})$ 输出 + 规范化副本 |
| `f2_slice_matrix_96x64` | `slice_matrix` | 96×64 CSR，384 nnz，切取 32×32 子块 | $O(\text{选中行范围的行数}+\text{选中范围内存储项})$ | $O(\mathrm{nnz}_{\text{slice}})$ 输出 |

## 正确性前置断言

每个 `@bench` test 在计时前验证：

1. **范数**：将矩阵展开为稠密参考（仅用于 128×128 小规模基准）计算 Frobenius、行和范数与最大绝对值，并手动计算向量 $\ell_1/\ell_2/\ell_\infty$，与公开 API 在相对容差 `1e-9` 内对拍。
2. **模式集合运算**：先用 2×3 小手算矩阵断言并/交/差的列索引与值，再在大矩阵上校验并集包含交集/差集且保留显式 `cols`。
3. **Kronecker 积**：先对 2×2 与 2×2 手算矩阵逐元素对比稠密结果（含零乘积省略与有序布局），再校验 8×8×8×8 输出显式形状 64×64。
4. **转置/逐元素除法/切片**：用稠密参考对拍 $A^Tx$、$A^TAx$，校验除法结果与切片维度/显式 `cols`。

若任一正确性断言失败，benchmark 不会进入计时阶段。
