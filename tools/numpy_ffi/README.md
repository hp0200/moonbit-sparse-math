# Python / NumPy 与 MoonBit 稀疏求解互操作示例

本目录是**纯演示用胶水**，不会修改主库依赖，也不会让核心库依赖 Python、NumPy 或 Wasm 运行时。目标是用最小的 C ABI 展示：Python/NumPy 如何把 CSR 稀疏矩阵和稠密向量传给 MoonBit 求解入口，再取回结果。

## 目录内容

- `interop_demo.py`：可运行的最小示例，包含 NumPy 参考实现、`ctypes` Native 动态库调用和可选 `wasmtime` Wasm 调用。
- `README.md`：本说明。

## 快速运行

```bash
# 仅验证 CSR 打包、NumPy 参考 SpMV/PCG（无需 C 编译器或 Wasm 运行时）
python tools/numpy_ffi/interop_demo.py

# 加载实现了下述 C ABI 的 Native 动态库（Linux .so / Windows .dll / macOS .dylib）
python tools/numpy_ffi/interop_demo.py --library /path/to/libmoonbit_sparse.so

# 需要先 pip install wasmtime；Wasm 模块需导出 memory / moonbit_alloc / moonbit_free 及求解函数
python tools/numpy_ffi/interop_demo.py --wasm /path/to/module.wasm
```

默认矩阵为 README 中的经典 3×3 SPD 示例：

```text
A = [[4, 1, 0],
     [1, 3, 1],
     [0, 1, 2]],  b = [1, 2, 3],  x* = [2/9, 1/9, 13/9]
```

脚本会先验证 NumPy 参考路径，再在提供 `--library` / `--wasm` 时与外部实现逐项对拍。

## 约定 ABI

矩阵采用 **0-based CSR**：`row_ptr` 长度为 `rows + 1`，`col_indices` 与 `values` 长度为 `nnz`；所有数组连续存储，整数为 `int32`，浮点为 `float64`。调用方预先分配输出缓冲区，跨 FFI 边界不转移内存所有权。

```c
int32_t moonbit_sparse_spmv_f64(
    int32_t rows, int32_t cols,
    const int32_t *row_ptr, int32_t nnz,
    const int32_t *col_indices, const double *values,
    const double *x, double *y_out);

int32_t moonbit_sparse_pcg_solve_f64(
    int32_t rows, int32_t cols,
    const int32_t *row_ptr, int32_t nnz,
    const int32_t *col_indices, const double *values,
    const double *b, double tol, int32_t max_iter,
    double *x_out);
```

返回值：

| 返回值 | 含义 |
| ---: | --- |
| `0` | 成功 |
| `1` | 维度或参数不合法（`DimensionMismatch`） |
| `2` | 数值异常或不收敛（`NumericalBreakdown` / `NotConverged`） |

主库当前不强制暴露 C ABI；在 Native 构建中可通过 MoonBit 的 C ABI 导出能力或一层薄 C shim 暴露上述两个符号，再交给 `ctypes` 调用。导出时请保持结构体/数组布局与上表一致，且不要把 MoonBit `Array` 内部指针直接跨语言传递。

## Native + ctypes 流程

`interop_demo.py` 中的 `CTypesSparseBackend` 展示了完整做法：

1. `ctypes.CDLL(path)` 加载动态库；
2. 为两个函数设置 `argtypes` / `restype`；
3. 使用 `numpy.ascontiguousarray` 保证数组连续且 dtype 正确；
4. 用 `array.ctypes.data_as(ctypes.POINTER(...))` 传入指针；
5. 检查返回码，再用 `numpy.allclose` 与解析解/参考实现比较。

注意：

- NumPy 数组必须在调用期间保持存活；不要把临时数组的裸指针传给异步任务。
- 输出缓冲区由 Python 分配（`np.zeros`），Native 端只写入结果，可避免跨分配器释放问题。
- 若 Native 端使用多线程或异常机制，需要在导出边界转换为返回码，避免异常穿过 `extern "C"` 边界。

## Wasm / wasmtime / Pyodide 流程

### wasmtime（CPython）

Wasm 没有进程内指针，改为 i32 线性内存地址。模块需额外导出：

```text
moonbit_alloc(byte_count: i32) -> i32
moonbit_free(pointer: i32) -> ()
```

`interop_demo.py --wasm` 会：

1. 调用 `moonbit_alloc` 为 `row_ptr`、`col_indices`、`values`、`x`/`b` 和输出缓冲区分配线性内存；
2. 通过 `memory.write` 写入连续字节；
3. 调用 `moonbit_sparse_spmv_f64` / `moonbit_sparse_pcg_solve_f64`（指针参数为 i32）；
4. 从 `memory.read` 读回 `float64` 结果并用 `moonbit_free` 释放缓冲区。

未安装 `wasmtime` 时脚本会打印跳过提示并返回 0，不影响本地 NumPy 参考校验。

### Pyodide / 浏览器

Pyodide 运行在浏览器 Wasm 中，推荐用 JS 胶水把 Wasm 导出包装成 JS 函数，再通过 `pyodide.ffi.to_js` 传入 TypedArray：

```python
import numpy as np
from pyodide.ffi import to_js
import js

row_ptr = np.ascontiguousarray([0, 2, 5, 7], dtype=np.int32)
col_indices = np.ascontiguousarray([0, 1, 0, 1, 2, 1, 2], dtype=np.int32)
values = np.ascontiguousarray([4.0, 1.0, 1.0, 1.0, 3.0, 1.0, 2.0], dtype=np.float64)
rhs = np.ascontiguousarray([1.0, 2.0, 3.0], dtype=np.float64)

# 页面 JS 侧将 TypedArray 拷贝到 Wasm 线性内存并调用导出的求解函数。
result = js.moonbitSparse.pcgSolve(
    to_js(row_ptr), to_js(col_indices), to_js(values), to_js(rhs), 1e-10, 100
)
print(result)
```

如果希望沿用 `ctypes` 写法，需要将 Native C ABI 封装通过 Emscripten 编译为 side module（`.so`/`.wasm`）后在 Pyodide 中 `ctypes.CDLL` 加载；普通 MoonBit Wasm 模块并不自动具备 Emscripten side module 的符号表，需按 Pyodide 的 C 扩展约定单独构建。

## 与主库的关系

- 本目录只提供互操作示例，不参与 `moon test` 与核心包编译。
- 主库 API 仍为纯 MoonBit；若未来将 FFI 导出纳入正式范围，应单独定义稳定 ABI 版本与内存安全测试。
