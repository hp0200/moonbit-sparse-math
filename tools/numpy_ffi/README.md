# Python / NumPy 与 MoonBit 稀疏求解互操作示例

本目录是纯演示用胶水，不改变主库依赖，也不会让核心库依赖 Python、NumPy 或 Wasm 运行时。它通过一层最小的 C ABI 展示：Python/NumPy 如何把 0-based CSR 稀疏矩阵和稠密向量传给 MoonBit 求解入口，再取回结果。

Wasm 路径已在当前 rc3 工具链复测通过（`moon build tools/numpy_ffi --target wasm --release` + `wasmtime 51.0.0` 对拍 SpMV / PCG）；Native 路径的 MoonBit 静态库可成功构建，DLL 链接需要本机 C 工具链具备完整的 Windows 运行库/导入库（见下方前提说明）。

## 目录内容

- `ffi.mbt`：MoonBit 侧参数校验、CSR 构造与求解导出，使用当前 rc3 `#export_name` 写法。Native 目标导出 `mbt_spmv_f64` / `mbt_pcg_solve_f64`；Wasm 目标导出 `moonbit_sparse_spmv_f64` / `moonbit_sparse_pcg_solve_f64` / `moonbit_alloc` / `moonbit_free`。
- `native_stub.c`：Native 目标使用的指针读写辅助函数，供 `ffi.mbt` 从 C 缓冲区读取/写入数组。
- `native_shim.c`：薄 C ABI 封装，首次调用时执行 `moonbit_init()`，再转发到 MoonBit 导出符号，向 Python 暴露 `moonbit_sparse_spmv_f64` / `moonbit_sparse_pcg_solve_f64`。
- `moon.pkg`：`foreign_library` 包配置，支持 `native+wasm`，声明 `native-stub` 与 Wasm 导出内存名 `memory`。
- `pkg.generated.mbti`：MoonBit 生成的包接口快照。
- `interop_demo.py`：可运行示例，包含 NumPy 参考实现、`ctypes` Native 调用与 `wasmtime` Wasm 调用。
- `README.md`：本说明。

## 环境要求

- Python 3.10+ 与 NumPy（`python -m pip install numpy`）。
- Wasm 路径：`wasmtime` Python 包（`python -m pip install wasmtime`）。
- Native 路径：MoonBit CLI 与本机 C 工具链。Windows 上已验证的命令使用 Zig 自带 Clang/LLD（`python -m pip install ziglang`）；如果已安装 MSVC / LLVM clang，也可直接使用本机工具链。

本次复核环境：Windows 11、MoonBit CLI `0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9`、Python `3.12.0`、NumPy `2.5.4`、`wasmtime 51.0.0`、`ziglang 0.17.1`（内置 Clang `22.1.8` / LLD）。

## 实测默认用例

脚本使用经典 3×3 SPD 矩阵：

```text
A = [[4, 1, 0],
     [1, 3, 1],
     [0, 1, 2]],  b = [1, 2, 3],  x* = [2/9, 1/9, 13/9]
```

脚本先验证 NumPy 参考 SpMV / PCG，再在提供 `--library` 或 `--wasm` 时与 MoonBit 实现逐项对拍。

### 1. 仅运行 NumPy 参考自检

```bash
python tools/numpy_ffi/interop_demo.py
```

### 2. Wasm FFI（`wasmtime`，已实测）

```bash
python -m pip install numpy wasmtime
moon build tools/numpy_ffi --target wasm --release
python tools/numpy_ffi/interop_demo.py --wasm _build/wasm/release/build/tools/numpy_ffi/numpy_ffi.wasm
```

预期输出包含：

```text
[wasm] spmv matches NumPy reference
[wasm] pcg solution = [0.2222222222222222, 0.11111111111111113, 1.4444444444444444]
```

`--wasm` 明确依赖 `wasmtime`；未安装时脚本会输出安装提示并以非零状态退出，不会伪装成跳过成功。

### 3. Native FFI（`ctypes`，需要完整 C 工具链）

在 PowerShell 中执行：

```powershell
moon build tools/numpy_ffi --target native --release --output-json
python -m pip install ziglang
python -m ziglang cc -target x86_64-windows-gnu -shared -O2 `
  tools/numpy_ffi/native_shim.c `
  _build/native/release/build/tools/numpy_ffi/numpy_ffi.lib `
  "-I$env:USERPROFILE\.moon\include" `
  -lbcrypt -lws2_32 -liphlpapi -lshell32 -luser32 -ldbghelp -lapi-ms-win-core-path-l1-1-0 `
  -o _build/native/moonbit_sparse_ffi.dll
python tools/numpy_ffi/interop_demo.py --library _build/native/moonbit_sparse_ffi.dll
```

> 若本机 `python -m ziglang cc -target x86_64-windows-gnu` 因 Zig 安装缺少 MinGW/MSVC 运行库而报 `libLIBCMT.a` / `libOLDNAMES.a` / `libuuid.a` 不存在，请改用完整 Zig 发行版，或使用已配置的 MSVC / LLVM clang 按相同 ABI 链接 `native_shim.c` 与 `_build/native/release/build/tools/numpy_ffi/numpy_ffi.lib`；这不影响 MoonBit 静态库本身的构建与 Wasm 路径。

预期输出包含：

```text
[ctypes] spmv matches NumPy reference: [3.0, 0.0, 3.0]
[ctypes] pcg solution = [0.2222222222222222, 0.11111111111111113, 1.4444444444444444] residual=0.000e+00
```

`python -m ziglang cc` 提供便携的 Clang / LLD；若系统已有 MSVC、LLVM clang 或其他可用的 C 编译器，也可用对应工具链接同一静态库。`native_shim.c` 在首次调用时初始化 MoonBit 运行时，`interop_demo.py` 也会在动态库导出 `moonbit_sparse_init` 时显式调用它。

## 约定 ABI

矩阵采用 0-based CSR：`row_ptr` 长度为 `rows + 1`，`col_indices` 与 `values` 长度为 `nnz`；所有数组连续存储，整数为 `int32`，浮点为 `float64`。调用方预先分配输出缓冲区，跨 FFI 边界不转移内存所有权。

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
| `1` | 维度或参数不合法（`DimensionMismatch` 或前置参数校验失败） |
| `2` | 数值异常、不收敛或结构奇异（`NumericalBreakdown` / `NotConverged` / `StructuralSingular`） |

## Native + ctypes 要点

`interop_demo.py` 中的 `CTypesSparseBackend` 展示了完整做法：

1. `ctypes.CDLL(path)` 加载动态库，并在导出 `moonbit_sparse_init` 时先初始化 MoonBit 运行时；
2. 为两个函数设置 `argtypes` / `restype`；
3. 使用 `numpy.ascontiguousarray` 保证数组连续且 dtype 正确；
4. 用 `array.ctypes.data_as(ctypes.POINTER(...))` 传入指针；
5. 检查返回码，再用 `numpy.allclose` 与解析解/参考实现比较。

- NumPy 数组必须在调用期间保持存活；不要把临时数组的裸指针传给异步任务。
- 输出缓冲区由 Python 分配（`np.zeros`），Native 端只写入结果，可避免跨分配器释放问题。
- 所有异常与数值错误都在 MoonBit 边界转换为返回码，不会穿越 `extern "C"` 边界。

## Wasm / wasmtime 要点

Wasm 没有进程内指针，改为 i32 线性内存地址。模块额外导出：

```text
moonbit_alloc(byte_count: i32) -> i32
moonbit_free(pointer: i32) -> ()
```

`interop_demo.py --wasm` 会：

1. 调用 `moonbit_alloc` 为 `row_ptr`、`col_indices`、`values`、`x`/`b` 和输出缓冲区分配线性内存；
2. 通过 `memory.write` 写入连续字节；
3. 调用 `moonbit_sparse_spmv_f64` / `moonbit_sparse_pcg_solve_f64`（指针参数为 i32）；
4. 从 `memory.read` 读回 `float64` 结果并调用 `moonbit_free`。

## Pyodide / 浏览器集成示意

Pyodide 运行在浏览器 Wasm 中。当前仓库的本地实测覆盖 `wasmtime`（CPython）与 Native `ctypes`；要在 Pyodide 中加载本模块，需要由应用侧 JS 胶水把导出的 Wasm 函数包装成 JS 函数，并把 TypedArray 拷贝到模块线性内存后再调用：

```javascript
// 页面 JS 侧示意：将 TypedArray 写入 module 线性内存后调用 wasm 导出。
function pcgSolve(module, rowPtr, colIndices, values, rhs, tol, maxIter) {
  const ptr = module.allocBytes(rowPtr, colIndices, values, rhs);
  try {
    return module.pcgSolve(ptr, tol, maxIter);
  } finally {
    module.freeBytes(ptr);
  }
}
```

```python
import numpy as np
from pyodide.ffi import to_js
import js

row_ptr = np.ascontiguousarray([0, 2, 5, 7], dtype=np.int32)
col_indices = np.ascontiguousarray([0, 1, 0, 1, 2, 1, 2], dtype=np.int32)
values = np.ascontiguousarray([4.0, 1.0, 1.0, 1.0, 3.0, 1.0, 2.0], dtype=np.float64)
rhs = np.ascontiguousarray([1.0, 2.0, 3.0], dtype=np.float64)

result = js.pythonSparseBridge.pcgSolve(
    to_js(row_ptr), to_js(col_indices), to_js(values), to_js(rhs), 1e-10, 100
)
print(result)
```

普通 MoonBit Wasm 模块不自动具备 Emscripten side module 的符号表，因此不能直接在 Pyodide 里用 `ctypes.CDLL` 加载；上述 JS 桥接是浏览器端最小集成方式。

## 与主库的关系

- 核心库仍为纯 MoonBit，不依赖 Python、NumPy 或本目录；`tools/numpy_ffi/` 是独立 `foreign_library` 包，供示例与外部调用构建。
- `moon check --target all` 会检查本目录的 MoonBit 源码；主库 `moon test` 不运行 Python 脚本。
- 如需将 C ABI 纳入正式发布，应固定 ABI 版本并补充跨平台内存安全测试。
