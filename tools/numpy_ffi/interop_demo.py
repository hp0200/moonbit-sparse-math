#!/usr/bin/env python3
"""Minimal Python/NumPy <-> MoonBit sparse solver interop demo.

The demo defines a small flat C ABI for passing CSR matrices and dense vectors
across an FFI boundary:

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

Return status: 0 = success, 1 = invalid argument/dimension,
2 = numerical breakdown, non-convergence, or structural singularity.

Modes:
  * ``python tools/numpy_ffi/interop_demo.py``
      Validate CSR packing and the NumPy reference SpMV/PCG path only.
  * ``python tools/numpy_ffi/interop_demo.py --library libmoonbit_sparse.so``
      Load a native shared library with ``ctypes`` and call the two exported
      functions using NumPy buffers.
  * ``python tools/numpy_ffi/interop_demo.py --wasm module.wasm``
      Require ``wasmtime`` and load a Wasm module exporting ``memory``,
      ``moonbit_alloc``, ``moonbit_free`` and the same two solver functions
      with i32 pointers, then pass the CSR arrays through linear memory.
"""

from __future__ import annotations

import argparse
import ctypes
import math
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any


try:
    import numpy as np
except ImportError:  # pragma: no cover - exercised only without NumPy
    np = None  # type: ignore[assignment]


STATUS_TEXT = {
    0: "ok",
    1: "DimensionMismatch / invalid argument",
    2: "NumericalBreakdown / NotConverged / StructuralSingular",
}

DEFAULT_DENSE = [
    [4.0, 1.0, 0.0],
    [1.0, 3.0, 1.0],
    [0.0, 1.0, 2.0],
]
DEFAULT_X = [1.0, -1.0, 2.0]
DEFAULT_B = [1.0, 2.0, 3.0]
EXPECTED_SOLUTION = [2.0 / 9.0, 1.0 / 9.0, 13.0 / 9.0]


@dataclass(frozen=True)
class CSRMatrix:
    rows: int
    cols: int
    row_ptr: Any
    col_indices: Any
    values: Any

    @property
    def nnz(self) -> int:
        return int(self.values.size)

    def validate(self) -> None:
        if self.rows < 0 or self.cols < 0:
            raise ValueError("rows and cols must be non-negative")
        if self.row_ptr.size != self.rows + 1:
            raise ValueError("row_ptr must have length rows + 1")
        if self.col_indices.size != self.values.size:
            raise ValueError("col_indices and values must have the same length")
        if self.row_ptr[0] != 0 or self.row_ptr[-1] != self.nnz:
            raise ValueError("row_ptr must start at 0 and end at nnz")
        if np.any(self.row_ptr[1:] < self.row_ptr[:-1]):
            raise ValueError("row_ptr must be monotonic")
        if np.any(self.col_indices < 0) or np.any(self.col_indices >= self.cols):
            raise ValueError("col_indices contains an out-of-range column")


def csr_from_dense(dense: Any) -> CSRMatrix:
    array = np.ascontiguousarray(dense, dtype=np.float64)
    rows, cols = array.shape
    row_ptr = [0]
    col_indices = []
    values = []
    for row in array:
        for col, value in enumerate(row):
            if value != 0.0:
                col_indices.append(col)
                values.append(float(value))
        row_ptr.append(len(values))
    csr = CSRMatrix(
        rows=int(rows),
        cols=int(cols),
        row_ptr=np.ascontiguousarray(row_ptr, dtype=np.int32),
        col_indices=np.ascontiguousarray(col_indices, dtype=np.int32),
        values=np.ascontiguousarray(values, dtype=np.float64),
    )
    csr.validate()
    return csr


def reference_spmv(csr: CSRMatrix, x: Any) -> Any:
    vector = np.ascontiguousarray(x, dtype=np.float64)
    if vector.shape != (csr.cols,):
        raise ValueError("x length must equal cols")
    y = np.zeros(csr.rows, dtype=np.float64)
    for row in range(csr.rows):
        start = int(csr.row_ptr[row])
        end = int(csr.row_ptr[row + 1])
        if start != end:
            cols = csr.col_indices[start:end]
            y[row] = float(np.dot(csr.values[start:end], vector[cols]))
    return y


def reference_jacobi_pcg(
    csr: CSRMatrix,
    b: Any,
    *,
    tol: float,
    max_iter: int,
) -> tuple[Any, int, float]:
    if csr.rows != csr.cols:
        raise ValueError("PCG requires a square matrix")
    rhs = np.ascontiguousarray(b, dtype=np.float64)
    if rhs.shape != (csr.rows,):
        raise ValueError("b length must equal rows")
    diagonal = np.zeros(csr.rows, dtype=np.float64)
    for row in range(csr.rows):
        for pos in range(int(csr.row_ptr[row]), int(csr.row_ptr[row + 1])):
            if int(csr.col_indices[pos]) == row:
                diagonal[row] += float(csr.values[pos])
    if np.any(~np.isfinite(diagonal)) or np.any(diagonal == 0.0):
        raise ValueError("Jacobi preconditioner requires finite nonzero diagonal")
    inverse_diagonal = 1.0 / diagonal
    b_norm = float(np.linalg.norm(rhs))
    if b_norm == 0.0:
        return np.zeros(csr.rows, dtype=np.float64), 0, 0.0

    solution = np.zeros(csr.rows, dtype=np.float64)
    residual = rhs - reference_spmv(csr, solution)
    preconditioned = inverse_diagonal * residual
    direction = preconditioned.copy()
    rz = float(np.dot(residual, preconditioned))
    iterations = 0

    for iteration in range(1, max_iter + 1):
        relative = float(np.linalg.norm(residual) / b_norm)
        if relative <= tol:
            return solution, iterations, relative
        product = reference_spmv(csr, direction)
        denominator = float(np.dot(direction, product))
        if not math.isfinite(denominator) or abs(denominator) <= 1.0e-300:
            break
        alpha = rz / denominator
        solution = solution + alpha * direction
        residual = residual - alpha * product
        preconditioned = inverse_diagonal * residual
        rz_next = float(np.dot(residual, preconditioned))
        iterations = iteration
        if not math.isfinite(rz_next) or abs(rz) <= 1.0e-300:
            break
        beta = rz_next / rz
        direction = preconditioned + beta * direction
        rz = rz_next

    relative = float(np.linalg.norm(rhs - reference_spmv(csr, solution)) / b_norm)
    return solution, iterations, relative


def _check_status(status: int, operation: str) -> None:
    if status != 0:
        label = STATUS_TEXT.get(status, "unknown error")
        raise RuntimeError(f"{operation} failed with status {status} ({label})")


def _pointer(array: Any, ctype: Any) -> Any:
    return array.ctypes.data_as(ctypes.POINTER(ctype))


class CTypesSparseBackend:
    """Thin ctypes wrapper around the documented flat C ABI."""

    def __init__(self, library_path: Path) -> None:
        try:
            library = ctypes.CDLL(str(library_path))
        except OSError as exc:
            raise RuntimeError(f"failed to load native library {library_path}: {exc}") from exc
        try:
            self._spmv = library.moonbit_sparse_spmv_f64
            self._pcg = library.moonbit_sparse_pcg_solve_f64
        except AttributeError as exc:
            raise RuntimeError(
                "library must export moonbit_sparse_spmv_f64 and "
                "moonbit_sparse_pcg_solve_f64"
            ) from exc
        i32 = ctypes.c_int32
        f64 = ctypes.c_double
        i32_p = ctypes.POINTER(i32)
        f64_p = ctypes.POINTER(f64)
        self._i32 = i32
        self._f64 = f64
        self._spmv.argtypes = [i32, i32, i32_p, i32, i32_p, f64_p, f64_p, f64_p]
        self._spmv.restype = i32
        self._pcg.argtypes = [i32, i32, i32_p, i32, i32_p, f64_p, f64_p, f64, i32, f64_p]
        self._pcg.restype = i32
        init = getattr(library, "moonbit_sparse_init", None)
        if init is not None:
            init.argtypes = []
            init.restype = None
            init()

    def spmv(self, csr: CSRMatrix, x: Any) -> Any:
        csr.validate()
        vector = np.ascontiguousarray(x, dtype=np.float64)
        if vector.shape != (csr.cols,):
            raise ValueError("x length must equal cols")
        y = np.zeros(csr.rows, dtype=np.float64)
        status = int(
            self._spmv(
                csr.rows,
                csr.cols,
                _pointer(csr.row_ptr, self._i32),
                csr.nnz,
                _pointer(csr.col_indices, self._i32),
                _pointer(csr.values, self._f64),
                _pointer(vector, self._f64),
                _pointer(y, self._f64),
            )
        )
        _check_status(status, "spmv")
        return y

    def pcg_solve(self, csr: CSRMatrix, b: Any, tol: float, max_iter: int) -> Any:
        csr.validate()
        rhs = np.ascontiguousarray(b, dtype=np.float64)
        if rhs.shape != (csr.rows,):
            raise ValueError("b length must equal rows")
        solution = np.zeros(csr.rows, dtype=np.float64)
        status = int(
            self._pcg(
                csr.rows,
                csr.cols,
                _pointer(csr.row_ptr, self._i32),
                csr.nnz,
                _pointer(csr.col_indices, self._i32),
                _pointer(csr.values, self._f64),
                _pointer(rhs, self._f64),
                float(tol),
                int(max_iter),
                _pointer(solution, self._f64),
            )
        )
        _check_status(status, "pcg_solve")
        return solution


def run_wasm_demo(
    wasm_path: Path,
    csr: CSRMatrix,
    x: Any,
    b: Any,
    *,
    tol: float,
    max_iter: int,
) -> int:
    try:
        import wasmtime  # type: ignore[import-not-found]
    except ImportError:
        print(
            "error: wasmtime is required for --wasm; install it with "
            "`python -m pip install wasmtime`",
            file=sys.stderr,
        )
        return 1
    if not wasm_path.exists():
        print(f"error: wasm module not found: {wasm_path}", file=sys.stderr)
        return 1
    try:
        store = wasmtime.Store()
        try:
            store.set_wasi(wasmtime.WasiConfig())
        except Exception:
            pass
        module = wasmtime.Module.from_file(store.engine, str(wasm_path))
        linker = wasmtime.Linker(store.engine)
        linker.define_wasi()
        instance = linker.instantiate(store, module)
        exports = instance.exports(store)
        required = [
            "memory",
            "moonbit_alloc",
            "moonbit_free",
            "moonbit_sparse_spmv_f64",
            "moonbit_sparse_pcg_solve_f64",
        ]
        missing = [name for name in required if name not in exports]
        if missing:
            raise RuntimeError(f"Wasm module is missing exports: {', '.join(missing)}")
        memory = exports["memory"]
        alloc = exports["moonbit_alloc"]
        free = exports["moonbit_free"]
        wasm_spmv = exports["moonbit_sparse_spmv_f64"]
        wasm_pcg = exports["moonbit_sparse_pcg_solve_f64"]
        allocations: list[int] = []

        def write_array(array: Any) -> int:
            raw = np.ascontiguousarray(array).tobytes()
            pointer = int(alloc(store, len(raw)))
            if pointer <= 0:
                raise RuntimeError("moonbit_alloc returned a null pointer")
            allocations.append(pointer)
            memory.write(store, raw, pointer)
            return pointer

        try:
            row_ptr_ptr = write_array(csr.row_ptr)
            col_indices_ptr = write_array(csr.col_indices)
            values_ptr = write_array(csr.values)
            x_ptr = write_array(x)
            b_ptr = write_array(b)
            y_ptr = write_array(np.zeros(csr.rows, dtype=np.float64))
            solution_ptr = write_array(np.zeros(csr.rows, dtype=np.float64))
            status = int(
                wasm_spmv(
                    store,
                    csr.rows,
                    csr.cols,
                    row_ptr_ptr,
                    csr.nnz,
                    col_indices_ptr,
                    values_ptr,
                    x_ptr,
                    y_ptr,
                )
            )
            _check_status(status, "wasm spmv")
            y_bytes = memory.read(store, y_ptr, y_ptr + csr.rows * 8)
            y = np.frombuffer(y_bytes, dtype=np.float64).copy()
            status = int(
                wasm_pcg(
                    store,
                    csr.rows,
                    csr.cols,
                    row_ptr_ptr,
                    csr.nnz,
                    col_indices_ptr,
                    values_ptr,
                    b_ptr,
                    float(tol),
                    int(max_iter),
                    solution_ptr,
                )
            )
            _check_status(status, "wasm pcg_solve")
            solution_bytes = memory.read(store, solution_ptr, solution_ptr + csr.rows * 8)
            solution = np.frombuffer(solution_bytes, dtype=np.float64).copy()
        finally:
            for pointer in allocations:
                free(store, pointer)

        y_reference = reference_spmv(csr, x)
        if not np.allclose(y, y_reference, atol=1.0e-10, rtol=1.0e-10):
            print("error: Wasm SpMV output differs from NumPy reference", file=sys.stderr)
            return 1
        expected = np.asarray(EXPECTED_SOLUTION, dtype=np.float64)
        if not np.allclose(solution, expected, atol=1.0e-8, rtol=1.0e-8):
            print("error: Wasm PCG solution differs from analytic solution", file=sys.stderr)
            return 1
        print("[wasm] spmv matches NumPy reference")
        print(f"[wasm] pcg solution = {solution.tolist()}")
        return 0
    except Exception as exc:
        print(f"error: Wasm FFI demo failed: {exc}", file=sys.stderr)
        return 1


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, help="native shared library implementing the C ABI")
    parser.add_argument("--wasm", type=Path, help="Wasm module implementing the i32-pointer ABI")
    parser.add_argument("--tol", type=float, default=1.0e-10, help="PCG relative tolerance")
    parser.add_argument("--max-iter", type=int, default=100, help="PCG maximum iterations")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if np is None:
        print("error: NumPy is required (pip install numpy)", file=sys.stderr)
        return 2

    csr = csr_from_dense(DEFAULT_DENSE)
    x = np.asarray(DEFAULT_X, dtype=np.float64)
    b = np.asarray(DEFAULT_B, dtype=np.float64)
    dense = np.asarray(DEFAULT_DENSE, dtype=np.float64)
    expected = np.asarray(EXPECTED_SOLUTION, dtype=np.float64)

    y_reference = reference_spmv(csr, x)
    if not np.allclose(y_reference, dense @ x, atol=1.0e-12, rtol=1.0e-12):
        print("error: NumPy CSR SpMV reference mismatch", file=sys.stderr)
        return 1
    solution_reference, iterations, residual = reference_jacobi_pcg(
        csr, b, tol=args.tol, max_iter=args.max_iter
    )
    if not np.allclose(solution_reference, expected, atol=1.0e-8, rtol=1.0e-8):
        print("error: NumPy PCG reference mismatch", file=sys.stderr)
        return 1
    print(
        f"[reference] spmv={y_reference.tolist()} "
        f"pcg_iters={iterations} residual={residual:.3e}"
    )

    if args.library is not None:
        try:
            backend = CTypesSparseBackend(args.library)
            y = backend.spmv(csr, x)
            if not np.allclose(y, y_reference, atol=1.0e-10, rtol=1.0e-10):
                print("error: ctypes SpMV output differs from NumPy reference", file=sys.stderr)
                return 1
            solution = backend.pcg_solve(csr, b, args.tol, args.max_iter)
            if not np.allclose(solution, expected, atol=1.0e-8, rtol=1.0e-8):
                print("error: ctypes PCG solution differs from analytic solution", file=sys.stderr)
                return 1
            final_residual = float(
                np.linalg.norm(b - reference_spmv(csr, solution)) / np.linalg.norm(b)
            )
            print(f"[ctypes] spmv matches NumPy reference: {y.tolist()}")
            print(
                f"[ctypes] pcg solution = {solution.tolist()} "
                f"residual={final_residual:.3e}"
            )
            return 0
        except RuntimeError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 1

    if args.wasm is not None:
        return run_wasm_demo(
            args.wasm, csr, x, b, tol=args.tol, max_iter=args.max_iter
        )

    print("No --library or --wasm supplied; NumPy reference self-test passed.")
    print("Pass --library path/to/libmoonbit_sparse.so (or .dll) for ctypes FFI,")
    print("or --wasm path/to/module.wasm (requires wasmtime).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
