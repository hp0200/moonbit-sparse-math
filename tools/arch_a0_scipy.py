#!/usr/bin/env python3
"""Architecture A0 SciPy same-machine profiling baseline.

Reuses the matrix-loading, timing, fingerprint and memory helpers from
``tools/bench_vs_scipy.py`` and extends the profiling surface to the A0
checklist: SpMV storage formats, SpGEMM phases, iterative solvers, direct
solvers, eigen solvers, orderings and end-to-end import -> solve -> export
latency.  Only real measured values are written; operations not exposed by
SciPy (for example SELL-C-sigma storage or flexible GMRES) are marked
``not_available`` with an explicit reason.
"""

from __future__ import annotations

import argparse
import ctypes
import gc
import json
import math
import os
import platform
import sys
import tempfile
import time
import tracemalloc
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

import numpy as np
import scipy
from scipy import linalg, sparse
from scipy.io import mmread, mmwrite
from scipy.sparse.csgraph import reverse_cuthill_mckee
from scipy.sparse.linalg import (
    LinearOperator,
    bicgstab,
    cg,
    eigs,
    eigsh,
    gmres,
    splu,
)

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bench_vs_scipy as bvs  # noqa: E402

REPO_ROOT = bvs.REPO_ROOT
DEFAULT_MANIFEST = REPO_ROOT / "test_data" / "arch_a0_manifest.json"
DEFAULT_OUTPUT = REPO_ROOT / "test_data" / "arch_a0_scipy_baseline.json"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--only", help="comma-separated matrix ids")
    parser.add_argument(
        "--samples",
        type=int,
        default=5,
        help="number of timing samples for micro operations (default 5)",
    )
    return parser.parse_args()


def sample_timing(
    fn: Callable[[], Any],
    *,
    target_ms: float = 20.0,
    samples: int = 5,
    warmup: int = 1,
) -> tuple[Any, dict[str, Any]]:
    result: Any = None
    for _ in range(warmup):
        result = fn()
    t0 = time.perf_counter()
    result = fn()
    single_ms = (time.perf_counter() - t0) * 1000.0
    if single_ms <= 0.0:
        batch = 1000
    else:
        batch = max(1, min(50000, int(target_ms / single_ms)))
    values: list[float] = []
    for _ in range(samples):
        t0 = time.perf_counter()
        for _ in range(batch):
            result = fn()
        elapsed_ms = (time.perf_counter() - t0) * 1000.0 / batch
        values.append(elapsed_ms)
    sorted_values = sorted(values)
    median = sorted_values[len(sorted_values) // 2] if len(sorted_values) % 2 else 0.5 * (
        sorted_values[len(sorted_values) // 2 - 1] + sorted_values[len(sorted_values) // 2]
    )
    mean = sum(values) / len(values)
    variance = sum((v - mean) ** 2 for v in values) / (len(values) - 1) if len(values) > 1 else 0.0
    cv_pct = (math.sqrt(variance) / mean * 100.0) if mean > 0 else 0.0
    return result, {
        "median_ms": median,
        "min_ms": sorted_values[0],
        "max_ms": sorted_values[-1],
        "mean_ms": mean,
        "cv_pct": cv_pct,
        "samples_ms": values,
        "batch": batch,
    }


def time_single(fn: Callable[[], Any]) -> tuple[Any, float, int]:
    gc.collect()
    tracemalloc.start()
    t0 = time.perf_counter()
    try:
        result = fn()
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        _, peak = tracemalloc.get_traced_memory()
    finally:
        tracemalloc.stop()
    return result, elapsed_ms, int(peak)


def measure_peak(fn: Callable[[], Any]) -> tuple[Any, int]:
    return bvs.measure_peak_bytes(fn)


def process_memory() -> dict[str, Any]:
    if os.name != "nt":
        return {"status": "not_available", "reason": "Windows process memory API used for A0 baseline"}
    try:
        class PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
            _fields_ = [
                ("cb", ctypes.c_ulong),
                ("PageFaultCount", ctypes.c_ulong),
                ("PeakWorkingSetSize", ctypes.c_size_t),
                ("WorkingSetSize", ctypes.c_size_t),
                ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                ("PagefileUsage", ctypes.c_size_t),
                ("PeakPagefileUsage", ctypes.c_size_t),
                ("PrivateUsage", ctypes.c_size_t),
            ]

        kernel32 = ctypes.windll.kernel32
        psapi = ctypes.windll.psapi
        handle = kernel32.GetCurrentProcess()
        counters = PROCESS_MEMORY_COUNTERS_EX()
        counters.cb = ctypes.sizeof(counters)
        ok = psapi.GetProcessMemoryInfo(
            handle, ctypes.byref(counters), ctypes.sizeof(counters)
        )
        if not ok:
            return {"status": "failed", "reason": "GetProcessMemoryInfo returned 0"}
        return {
            "status": "ok",
            "peak_working_set_bytes": int(counters.PeakWorkingSetSize),
            "working_set_bytes": int(counters.WorkingSetSize),
            "peak_pagefile_bytes": int(counters.PeakPagefileUsage),
        }
    except Exception as exc:  # pragma: no cover - platform guard
        return {"status": "failed", "reason": f"{type(exc).__name__}: {exc}"}


def vector_bytes(values: np.ndarray) -> np.ndarray:
    return np.asarray(values, dtype=np.float64)


def compare_vectors(expected: np.ndarray, actual: np.ndarray) -> dict[str, Any]:
    expected = np.asarray(expected, dtype=np.float64)
    actual = np.asarray(actual, dtype=np.float64)
    if expected.shape != actual.shape:
        return {"matches": False, "max_abs_diff": None, "rel_l2_diff": None}
    finite = bool(np.all(np.isfinite(actual))) and bool(np.all(np.isfinite(expected)))
    if not finite:
        return {"matches": False, "max_abs_diff": None, "rel_l2_diff": None}
    diff = actual - expected
    max_abs = float(np.max(np.abs(diff))) if diff.size else 0.0
    norm = float(np.linalg.norm(expected))
    rel = float(np.linalg.norm(diff) / norm) if norm > 0 else float(np.linalg.norm(diff))
    matches = bool(max_abs <= 1e-9 * max(1.0, float(np.max(np.abs(expected))) if expected.size else 1.0))
    return {"matches": matches, "max_abs_diff": max_abs, "rel_l2_diff": rel}


def sparse_storage_bytes(matrix: sparse.spmatrix) -> int:
    if sparse.isspmatrix_csr(matrix) or sparse.isspmatrix_csc(matrix):
        return int(matrix.data.nbytes + matrix.indices.nbytes + matrix.indptr.nbytes)
    if sparse.isspmatrix_bsr(matrix):
        return int(
            matrix.data.nbytes
            + matrix.indices.nbytes
            + matrix.indptr.nbytes
        )
    if sparse.isspmatrix_lil(matrix):
        rows = sum(len(row) for row in matrix.rows)
        return int(rows * 12 + matrix.shape[0] * 16)
    if sparse.isspmatrix_dia(matrix):
        return int(matrix.data.nbytes + matrix.offsets.nbytes + matrix.offsets.size * 8)
    return int(matrix.data.nbytes)


def format_case(
    name: str,
    fn: Callable[[], Any],
    *,
    matrix: sparse.spmatrix,
    expected: np.ndarray,
    storage_bytes: int,
    vector_b: int,
    conversion_ms: float,
    conversion_peak: int | None,
    duration_cb: Callable[[float], dict[str, Any]] | None = None,
    status: str = "ok",
    reason: str = "",
    extra: dict[str, Any] | None = None,
) -> dict[str, Any]:
    result, timing = sample_timing(fn)
    actual = result if isinstance(result, np.ndarray) else np.asarray(result).reshape(-1)
    comparison = compare_vectors(expected, actual)
    effective = storage_bytes + vector_b
    gbps = effective / (timing["median_ms"] / 1000.0) / 1e9 if timing["median_ms"] > 0 else 0.0
    _, peak = measure_peak(fn)
    payload: dict[str, Any] = {
        "format": name,
        "status": status,
        "reason": reason,
        "timing": timing,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
        "storage_bytes": storage_bytes,
        "effective_bytes": effective,
        "gbps": gbps,
        "conversion_time_ms": conversion_ms,
        "conversion_memory_peak_bytes": conversion_peak,
        "matches_csr": comparison["matches"],
        "max_abs_diff": comparison["max_abs_diff"],
        "rel_l2_diff": comparison["rel_l2_diff"],
    }
    if extra:
        payload.update(extra)
    if duration_cb:
        payload["memory_process"] = duration_cb(0.0)
    return payload


def benchmark_spmv_a0(
    csr: sparse.csr_matrix,
    x: np.ndarray,
    expected: np.ndarray,
    *,
    samples: int,
) -> dict[str, Any]:
    rows, cols = csr.shape
    nnz = int(csr.nnz)
    csr_bytes = sparse_storage_bytes(csr)
    vector_b = int((rows + cols) * 8)
    formats: list[dict[str, Any]] = []
    # CSR
    result, timing = sample_timing(lambda: csr.dot(x), samples=samples)
    cmp = compare_vectors(expected, np.asarray(result).reshape(-1))
    _, peak = measure_peak(lambda: csr.dot(x))
    formats.append(
        {
            "format": "csr_scalar",
            "status": "ok",
            "reason": "",
            "timing": timing,
            "memory_peak_bytes": peak,
            "memory_method": "tracemalloc",
            "storage_bytes": csr_bytes,
            "effective_bytes": csr_bytes + vector_b,
            "gbps": (csr_bytes + vector_b) / (timing["median_ms"] / 1000.0) / 1e9
            if timing["median_ms"] > 0
            else 0.0,
            "conversion_time_ms": 0.0,
            "conversion_memory_peak_bytes": 0,
            "matches_csr": cmp["matches"],
            "max_abs_diff": cmp["max_abs_diff"],
            "rel_l2_diff": cmp["rel_l2_diff"],
            "note": "SciPy CSR compiled SpMV baseline; no separate SIMD/SELL API exposed",
        }
    )
    # BSR block sizes
    bsr_sizes = [2, 4] if rows <= 300000 and nnz <= 4_000_000 else [2]
    for bs in bsr_sizes:
        try:
            bsr, conv_ms, conv_peak = time_single(
                lambda bs=bs: csr.tobsr(blocksize=(bs, bs))
            )
            storage = sparse_storage_bytes(bsr)
            data, timing = sample_timing(lambda: bsr.dot(x), samples=samples)
            cmp = compare_vectors(expected, np.asarray(data).reshape(-1))
            _, peak = measure_peak(lambda: bsr.dot(x))
            padded_values = int(bsr.data.size)
            padding_ratio = (padded_values / nnz - 1.0) if nnz > 0 else 0.0
            formats.append(
                {
                    "format": f"bsr_scipy_b{bs}",
                    "status": "ok",
                    "reason": "",
                    "timing": timing,
                    "memory_peak_bytes": peak,
                    "memory_method": "tracemalloc",
                    "storage_bytes": storage,
                    "effective_bytes": storage + vector_b,
                    "gbps": (storage + vector_b) / (timing["median_ms"] / 1000.0) / 1e9
                    if timing["median_ms"] > 0
                    else 0.0,
                    "conversion_time_ms": conv_ms,
                    "conversion_memory_peak_bytes": conv_peak,
                    "padded_nnz": padded_values,
                    "padding_ratio": padding_ratio,
                    "matches_csr": cmp["matches"],
                    "max_abs_diff": cmp["max_abs_diff"],
                    "rel_l2_diff": cmp["rel_l2_diff"],
                }
            )
        except Exception as exc:
            formats.append(
                {
                    "format": f"bsr_scipy_b{bs}",
                    "status": "failed",
                    "reason": f"{type(exc).__name__}: {exc}",
                }
            )
    # LIL
    if rows <= 300000 and nnz <= 4_000_000:
        try:
            lil, conv_ms, conv_peak = time_single(lambda: csr.tolil())
            storage = sparse_storage_bytes(lil)
            data, timing = sample_timing(lambda: lil.dot(x), samples=samples)
            cmp = compare_vectors(expected, np.asarray(data).reshape(-1))
            _, peak = measure_peak(lambda: lil.dot(x))
            formats.append(
                {
                    "format": "lil_scipy",
                    "status": "ok",
                    "reason": "",
                    "timing": timing,
                    "memory_peak_bytes": peak,
                    "memory_method": "tracemalloc",
                    "storage_bytes": storage,
                    "effective_bytes": storage + vector_b,
                    "gbps": (storage + vector_b) / (timing["median_ms"] / 1000.0) / 1e9
                    if timing["median_ms"] > 0
                    else 0.0,
                    "conversion_time_ms": conv_ms,
                    "conversion_memory_peak_bytes": conv_peak,
                    "matches_csr": cmp["matches"],
                    "max_abs_diff": cmp["max_abs_diff"],
                    "rel_l2_diff": cmp["rel_l2_diff"],
                }
            )
        except Exception as exc:
            formats.append(
                {
                    "format": "lil_scipy",
                    "status": "failed",
                    "reason": f"{type(exc).__name__}: {exc}",
                }
            )
    else:
        formats.append(
            {
                "format": "lil_scipy",
                "status": "skipped_size_guard",
                "reason": f"LIL guard rows<=300000 and nnz<=4000000; rows={rows}, nnz={nnz}",
            }
        )
    # DIA guard
    coo = csr.tocoo()
    offsets = coo.col - coo.row
    if offsets.size:
        min_off = int(offsets.min())
        max_off = int(offsets.max())
        span = max_off - min_off + 1
        min_dim = min(rows, cols)
        estimated = span * min_dim
    else:
        min_off = max_off = 0
        span = 1
        estimated = min(rows, cols)
    if estimated <= 20_000_000:
        try:
            dia, conv_ms, conv_peak = time_single(lambda: csr.todia())
            storage = sparse_storage_bytes(dia)
            data, timing = sample_timing(lambda: dia.dot(x), samples=samples)
            cmp = compare_vectors(expected, np.asarray(data).reshape(-1))
            _, peak = measure_peak(lambda: dia.dot(x))
            formats.append(
                {
                    "format": "dia_scipy",
                    "status": "ok",
                    "reason": "",
                    "timing": timing,
                    "memory_peak_bytes": peak,
                    "memory_method": "tracemalloc",
                    "storage_bytes": storage,
                    "effective_bytes": storage + vector_b,
                    "gbps": (storage + vector_b) / (timing["median_ms"] / 1000.0) / 1e9
                    if timing["median_ms"] > 0
                    else 0.0,
                    "conversion_time_ms": conv_ms,
                    "conversion_memory_peak_bytes": conv_peak,
                    "matches_csr": cmp["matches"],
                    "max_abs_diff": cmp["max_abs_diff"],
                    "rel_l2_diff": cmp["rel_l2_diff"],
                    "bandwidth": int(max(abs(max_off), abs(min_off))),
                }
            )
        except Exception as exc:
            formats.append(
                {
                    "format": "dia_scipy",
                    "status": "failed",
                    "reason": f"{type(exc).__name__}: {exc}",
                }
            )
    else:
        formats.append(
            {
                "format": "dia_scipy",
                "status": "skipped_size_guard",
                "reason": f"DIA span={span} x min_dim={min_dim} estimates {estimated} cells > 20000000 guard; offsets=[{min_off},{max_off}]",
            }
        )
    formats.append(
        {
            "format": "sell_simd_sigma2",
            "status": "not_available",
            "reason": "SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR/LIL/DIA as external reference.",
        }
    )
    return {"rows": rows, "cols": cols, "nnz": nnz, "formats": formats}


def predicted_spgemm_cost(a: sparse.csr_matrix, b: sparse.csr_matrix) -> int:
    if a.nnz == 0:
        return 0
    b_row_nnz = np.diff(b.indptr).astype(np.int64)
    return int(np.sum(b_row_nnz[a.indices]))


def benchmark_spgemm_a0(
    csr: sparse.csr_matrix, *, samples: int
) -> dict[str, Any]:
    rows, cols = csr.shape
    square = rows == cols
    if square:
        b = csr
        transpose_ms = 0.0
        transpose_peak = 0
    else:
        t0 = time.perf_counter()
        b = csr.T.tocsr()
        transpose_ms = (time.perf_counter() - t0) * 1000.0
        transpose_peak = 0
    cost = predicted_spgemm_cost(csr, b)
    if cost > 150_000_000:
        return {
            "status": "skipped_size_guard",
            "reason": f"predicted multiply-add cost {cost} exceeds 150000000 guard",
            "rows": rows,
            "cols": cols,
            "input_nnz_a": int(csr.nnz),
            "input_nnz_b": int(b.nnz),
            "predicted_multiply_adds": cost,
            "operation": "A * A" if square else "A * A^T",
            "transpose_conversion_time_ms": transpose_ms,
        }
    result, timing = sample_timing(lambda: csr @ b, target_ms=20.0, samples=max(1, samples - 2))
    out = result.tocsr()
    _, peak = measure_peak(lambda: csr @ b)
    output_nnz = int(out.nnz)
    max_input = max(int(csr.nnz), int(b.nnz))
    growth = output_nnz / max_input if max_input else 0.0
    fill_ratio = output_nnz / (rows * b.shape[1]) if rows and b.shape[1] else 0.0
    # Pattern-only boolean product as a compiled symbolic-pass proxy.
    bool_csr = csr.astype(bool)
    bool_b = b.astype(bool)
    bool_out, bool_timing = sample_timing(
        lambda: bool_csr @ bool_b, target_ms=20.0, samples=max(1, samples - 2)
    )
    _, bool_peak = measure_peak(lambda: bool_csr @ bool_b)
    conversions: list[dict[str, Any]] = []
    if output_nnz <= 3_000_000:
        for name, fn in (
            ("bsr_block2", lambda out=out: out.tobsr(blocksize=(2, 2))),
            ("lil", lambda out=out: out.tolil()),
        ):
            try:
                _, cms, cpeak = time_single(fn)
                conversions.append(
                    {
                        "format": name,
                        "status": "ok",
                        "time_ms": cms,
                        "memory_peak_bytes": cpeak,
                    }
                )
            except Exception as exc:
                conversions.append(
                    {
                        "format": name,
                        "status": "failed",
                        "reason": f"{type(exc).__name__}: {exc}",
                    }
                )
    return {
        "status": "ok",
        "rows": rows,
        "cols": cols,
        "input_nnz_a": int(csr.nnz),
        "input_nnz_b": int(b.nnz),
        "output_nnz": output_nnz,
        "output_rows": int(out.shape[0]),
        "output_cols": int(out.shape[1]),
        "nnz_growth_vs_max_input": growth,
        "fill_ratio_output_over_rows_times_cols": fill_ratio,
        "predicted_multiply_adds": cost,
        "operation": "A * A" if square else "A * A^T",
        "transpose_conversion_time_ms": transpose_ms,
        "total": {
            "timing": timing,
            "memory_peak_bytes": peak,
            "memory_method": "tracemalloc",
        },
        "symbolic_proxy": {
            "method": "scipy boolean csr @ csr (compiled pattern product; not numerically equivalent to MoonBit harness bitmap probe)",
            "timing": bool_timing,
            "memory_peak_bytes": bool_peak,
            "pattern_nnz": int(bool_out.nnz),
        },
        "output_format_conversion": conversions,
        "note": "SciPy compiles SpGEMM in C; separate symbolic/numeric phases are not exposed. Boolean product timing is reported as a real compiled pattern-only proxy.",
    }


def _diag_inverse_operator(csr: sparse.csr_matrix) -> tuple[LinearOperator | None, str]:
    diag = csr.diagonal().astype(np.float64, copy=False)
    if diag.size == 0 or np.any(~np.isfinite(diag)) or np.any(diag == 0.0):
        return None, "Jacobi preconditioner requires finite nonzero diagonal"
    inv = 1.0 / diag
    op = LinearOperator(csr.shape, matvec=lambda v: inv * v, dtype=np.float64)
    return op, ""


def _iter_report(
    name: str,
    solver: Callable[[], tuple[Any, int]],
    csr: sparse.csr_matrix,
    b: np.ndarray,
    *,
    tol: float,
    max_iter: int,
    restart: int | None = None,
) -> dict[str, Any]:
    history: list[float] = []
    solution, info = solver()
    b_norm = float(np.linalg.norm(b))
    residual = float(np.linalg.norm(b - csr @ solution) / b_norm) if b_norm > 0 else 0.0
    timing_calls: list[float] = []
    for _ in range(3):
        t0 = time.perf_counter()
        solver()
        timing_calls.append((time.perf_counter() - t0) * 1000.0)
    timing_calls.sort()
    median_ms = timing_calls[1]
    _, peak = measure_peak(solver)
    converged = bool(info == 0 and math.isfinite(residual))
    status = "ok" if converged else "not_converged"
    payload: dict[str, Any] = {
        "solver": name,
        "status": status,
        "converged": converged,
        "info": int(info),
        "iterations": len(history),
        "tol": tol,
        "max_iter": max_iter,
        "time_ms": median_ms,
        "time_min_ms": timing_calls[0],
        "time_max_ms": timing_calls[2],
        "final_relative_residual": residual if math.isfinite(residual) else None,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
    }
    if restart is not None:
        payload["restart"] = restart
    return payload


def benchmark_pcg_a0(
    csr: sparse.csr_matrix,
    b: np.ndarray,
    *,
    positive_definite: bool,
    rows: int,
    tol: float = 1e-8,
) -> dict[str, Any]:
    if csr.shape[0] != csr.shape[1]:
        return {"solver": "PCG", "status": "not_applicable", "reason": "PCG requires square SPD matrix"}
    if not positive_definite:
        return {
            "solver": "PCG",
            "status": "not_applicable",
            "reason": "PCG scoped to manifest SPD matrices; non-SPD uses GMRES/BiCGSTAB",
        }
    max_iter = 3000 if rows <= 50000 else (1000 if rows <= 500000 else 200)
    precond, reason = _diag_inverse_operator(csr)
    if precond is None:
        return {"solver": "PCG", "status": "not_applicable", "reason": reason}
    count = {"n": 0}

    def cb(_xk: np.ndarray) -> None:
        count["n"] += 1

    def run() -> tuple[np.ndarray, int]:
        count["n"] = 0
        x, info = cg(csr, b, rtol=tol, atol=0.0, maxiter=max_iter, M=precond, callback=cb)
        return x, int(info)

    history: list[float] = []
    solution, info = run()
    # Re-run once to collect iteration count deterministically.
    count["n"] = 0
    solution2, info2 = cg(csr, b, rtol=tol, atol=0.0, maxiter=max_iter, M=precond, callback=cb)
    b_norm = float(np.linalg.norm(b))
    residual = float(np.linalg.norm(b - csr @ solution2) / b_norm) if b_norm > 0 else 0.0
    times: list[float] = []
    for _ in range(3):
        t0 = time.perf_counter()
        cg(csr, b, rtol=tol, atol=0.0, maxiter=max_iter, M=precond, callback=None)
        times.append((time.perf_counter() - t0) * 1000.0)
    times.sort()
    _, peak = measure_peak(
        lambda: cg(csr, b, rtol=tol, atol=0.0, maxiter=max_iter, M=precond)
    )
    converged = bool(info2 == 0 and math.isfinite(residual))
    return {
        "solver": "PCG",
        "preconditioner": "Jacobi",
        "status": "ok" if converged else "not_converged",
        "converged": converged,
        "info": int(info2),
        "iterations": count["n"],
        "tol": tol,
        "max_iter": max_iter,
        "time_ms": times[1],
        "time_min_ms": times[0],
        "time_max_ms": times[2],
        "final_relative_residual": residual if math.isfinite(residual) else None,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
        "note": "SciPy callback counts CG iterations; no Jacobi apply breakdown exposed.",
    }


def benchmark_gmres_a0(
    csr: sparse.csr_matrix,
    b: np.ndarray,
    *,
    positive_definite: bool,
    rows: int,
    tol: float = 1e-8,
) -> dict[str, Any]:
    if csr.shape[0] != csr.shape[1]:
        return {"solver": "GMRES", "status": "not_applicable", "reason": "GMRES requires square matrix"}
    if rows > 250000:
        return {
            "solver": "GMRES",
            "status": "skipped_size_guard",
            "reason": f"GMRES size guard rows<=250000; rows={rows}",
        }
    if positive_definite:
        return {
            "solver": "GMRES",
            "status": "not_applicable",
            "reason": "GMRES baseline scoped to non-SPD square matrices; SPD uses PCG",
        }
    restart = max(1, min(rows, 30))
    max_inner = 300
    max_cycles = max(1, math.ceil(max_inner / restart))
    count = {"n": 0}

    def cb(_norm: float) -> None:
        count["n"] += 1

    def run_count() -> tuple[np.ndarray, int]:
        count["n"] = 0
        x, info = gmres(
            csr,
            b,
            rtol=tol,
            atol=0.0,
            restart=restart,
            maxiter=max_cycles,
            callback=cb,
            callback_type="pr_norm",
        )
        return x, int(info)

    solution, info = run_count()
    b_norm = float(np.linalg.norm(b))
    residual = float(np.linalg.norm(b - csr @ solution) / b_norm) if b_norm > 0 else 0.0
    times: list[float] = []
    for _ in range(3):
        t0 = time.perf_counter()
        gmres(
            csr,
            b,
            rtol=tol,
            atol=0.0,
            restart=restart,
            maxiter=max_cycles,
            callback_type="pr_norm",
        )
        times.append((time.perf_counter() - t0) * 1000.0)
    times.sort()
    _, peak = measure_peak(
        lambda: gmres(
            csr,
            b,
            rtol=tol,
            atol=0.0,
            restart=restart,
            maxiter=max_cycles,
            callback_type="pr_norm",
        )
    )
    converged = bool(info == 0 and math.isfinite(residual))
    return {
        "solver": "GMRES",
        "preconditioner": "None",
        "status": "ok" if converged else "not_converged",
        "converged": converged,
        "info": int(info),
        "iterations": count["n"],
        "restart": restart,
        "max_iter": max_inner,
        "max_iter_cycles": max_cycles,
        "tol": tol,
        "time_ms": times[1],
        "time_min_ms": times[0],
        "time_max_ms": times[2],
        "final_relative_residual": residual if math.isfinite(residual) else None,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
        "note": "SciPy callback_type='pr_norm' counts inner Arnoldi iterations.",
    }


def benchmark_fgmres_a0(
    csr: sparse.csr_matrix, *, positive_definite: bool, rows: int
) -> dict[str, Any]:
    return {
        "solver": "FGMRES(m)",
        "status": "not_available",
        "reason": "scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported separately as closest reference, MoonBit FGMRES(m) timings are compared to SciPy GMRES with an explicit gap note.",
        "rows": rows,
        "positive_definite": positive_definite,
    }


def benchmark_bicgstab_a0(
    csr: sparse.csr_matrix,
    b: np.ndarray,
    *,
    rows: int,
    tol: float = 1e-8,
) -> dict[str, Any]:
    if csr.shape[0] != csr.shape[1]:
        return {
            "solver": "BiCGSTAB",
            "status": "not_applicable",
            "reason": "BiCGSTAB requires square matrix",
        }
    max_iter = 300 if rows <= 50000 else (200 if rows <= 500000 else 50)
    count = {"n": 0}

    def cb(_xk: np.ndarray) -> None:
        count["n"] += 1

    def run_count() -> tuple[np.ndarray, int]:
        count["n"] = 0
        x, info = bicgstab(csr, b, rtol=tol, atol=0.0, maxiter=max_iter, callback=cb)
        return x, int(info)

    solution, info = run_count()
    b_norm = float(np.linalg.norm(b))
    residual = float(np.linalg.norm(b - csr @ solution) / b_norm) if b_norm > 0 else 0.0
    times: list[float] = []
    for _ in range(3):
        t0 = time.perf_counter()
        bicgstab(csr, b, rtol=tol, atol=0.0, maxiter=max_iter)
        times.append((time.perf_counter() - t0) * 1000.0)
    times.sort()
    _, peak = measure_peak(
        lambda: bicgstab(csr, b, rtol=tol, atol=0.0, maxiter=max_iter)
    )
    converged = bool(info == 0 and math.isfinite(residual))
    return {
        "solver": "BiCGSTAB",
        "preconditioner": "None",
        "status": "ok" if converged else "not_converged",
        "converged": converged,
        "info": int(info),
        "iterations": count["n"],
        "tol": tol,
        "max_iter": max_iter,
        "time_ms": times[1],
        "time_min_ms": times[0],
        "time_max_ms": times[2],
        "final_relative_residual": residual if math.isfinite(residual) else None,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
        "note": "SciPy callback counts BiCGSTAB iterations (one callback per iteration).",
    }


def benchmark_direct_a0(csr: sparse.csr_matrix, *, spd: bool, rows: int) -> dict[str, Any]:
    result: dict[str, Any] = {
        "method": "SciPy",
        "sparse_lu": {"status": "not_applicable"},
        "cholesky": {"status": "not_applicable"},
        "ldlt": {"status": "not_applicable"},
    }
    if csr.shape[0] != csr.shape[1]:
        return {
            "sparse_lu": {"status": "not_applicable", "reason": "sparse LU requires square matrix"},
            "cholesky": {"status": "not_applicable", "reason": "requires square SPD matrix"},
            "ldlt": {"status": "not_applicable", "reason": "requires square symmetric matrix"},
        }
    if rows <= 4000:
        b = bvs.deterministic_vector(rows).astype(np.float64)
        try:
            (lu, factor_ms, factor_peak) = time_single(lambda: splu(csr.tocsc()))
            x, solve_ms, solve_peak = time_single(lambda: lu.solve(b))
            residual = float(np.linalg.norm(b - csr @ x) / np.linalg.norm(b))
            result["sparse_lu"] = {
                "status": "ok",
                "factor_time_ms": factor_ms,
                "factor_memory_peak_bytes": factor_peak,
                "solve_time_ms": solve_ms,
                "solve_memory_peak_bytes": solve_peak,
                "lower_nnz": int(lu.L.nnz),
                "upper_nnz": int(lu.U.nnz),
                "factor_nnz": int(lu.L.nnz + lu.U.nnz),
                "input_nnz": int(csr.nnz),
                "factor_over_input_nnz": (lu.L.nnz + lu.U.nnz) / max(1, int(csr.nnz)),
                "posterior_relative_residual": residual,
                "note": "SciPy SuperLU (splu) with default COLAMD column ordering",
            }
        except Exception as exc:
            result["sparse_lu"] = {
                "status": "failed",
                "error": f"{type(exc).__name__}: {exc}",
            }
    else:
        result["sparse_lu"] = {
            "status": "skipped_size_guard",
            "reason": f"sparse LU guard rows<=4000; rows={rows}",
        }
    # Dense Cholesky / LDL only for small matrices; sparse CHOLMOD not installed
    if rows <= 300 and spd:
        dense = csr.toarray()
        try:
            factor, factor_ms, factor_peak = time_single(
                lambda: linalg.cholesky(dense, lower=True, check_finite=False)
            )
            x, solve_ms, solve_peak = time_single(
                lambda: linalg.cho_solve((factor, True), bvs.deterministic_vector(rows).astype(np.float64), check_finite=False)
            )
            bvec = bvs.deterministic_vector(rows).astype(np.float64)
            residual = float(np.linalg.norm(bvec - dense @ x) / np.linalg.norm(bvec))
            result["cholesky"] = {
                "status": "ok",
                "implementation": "scipy.linalg.cholesky dense (no sparse CHOLMOD/scikit-sparse installed)",
                "factor_time_ms": factor_ms,
                "factor_memory_peak_bytes": factor_peak,
                "solve_time_ms": solve_ms,
                "solve_memory_peak_bytes": solve_peak,
                "posterior_relative_residual": residual,
                "workspace_bytes_analytic": rows * rows * 8,
            }
        except Exception as exc:
            result["cholesky"] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
    elif spd:
        result["cholesky"] = {
            "status": "not_available",
            "reason": "scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace",
            "dense_workspace_bytes_analytic": rows * rows * 8,
        }
    if rows <= 300:
        dense = csr.toarray()
        bvec = bvs.deterministic_vector(rows).astype(np.float64)
        try:
            (lu_dense, d, perm), factor_ms, factor_peak = time_single(
                lambda: linalg.ldl(dense, lower=True, hermitian=True, check_finite=False)
            )
            # Residual proxy for dense LDL decomposition A = L D L^H with permutation.
            if perm is not None:
                permuted = dense[np.ix_(perm, perm)]
                x_perm = linalg.solve(lu_dense * np.diag(d) @ lu_dense.T if False else lu_dense @ (d[:, None] * lu_dense.T), bvec[perm], check_finite=False)
                x = np.empty_like(x_perm)
                x[perm] = x_perm
            else:
                x = linalg.solve(lu_dense @ (d[:, None] * lu_dense.T), bvec, check_finite=False)
            residual = float(np.linalg.norm(bvec - dense @ x) / np.linalg.norm(bvec))
            result["ldlt"] = {
                "status": "ok",
                "implementation": "scipy.linalg.ldl dense (no sparse LDL package installed)",
                "factor_time_ms": factor_ms,
                "factor_memory_peak_bytes": factor_peak,
                "posterior_relative_residual": residual,
                "workspace_bytes_analytic": rows * rows * 8,
            }
        except Exception as exc:
            result["ldlt"] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
    else:
        result["ldlt"] = {
            "status": "not_available",
            "reason": "sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300",
        }
    return result


def _eigen_residual_from_vectors(csr: sparse.csr_matrix, values: np.ndarray, vectors: np.ndarray) -> float:
    max_res = 0.0
    for k in range(vectors.shape[1]):
        v = vectors[:, k]
        lam = values[k]
        res = float(np.linalg.norm(csr @ v - lam * v))
        scale = max(1.0, float(np.linalg.norm(csr @ v)), abs(float(lam)) * float(np.linalg.norm(v)))
        max_res = max(max_res, res / scale)
    return max_res


def benchmark_eigen_a0(
    csr: sparse.csr_matrix, *, symmetric: bool, spd: bool, rows: int
) -> dict[str, Any]:
    out: dict[str, Any] = {
        "lanczos": {"status": "not_applicable"},
        "arnoldi": {"status": "not_applicable"},
        "shift_invert": {"status": "not_applicable"},
        "generalized": {"status": "not_applicable"},
        "restarted_arnoldi": {"status": "not_applicable"},
        "real_schur": {"status": "not_applicable"},
    }
    if csr.shape[0] != csr.shape[1]:
        return {"status": "not_applicable", "reason": "eigen benchmarks require square matrix"}
    k = min(3, max(1, rows - 1))
    if symmetric and rows <= 12000:
        try:
            t0 = time.perf_counter()
            vals, vecs = eigsh(csr, k=k, which="LM", maxiter=100, tol=1e-8)
            elapsed_ms = (time.perf_counter() - t0) * 1000.0
            residual = _eigen_residual_from_vectors(csr, vals, vecs)
            out["lanczos"] = {
                "status": "ok",
                "k": int(k),
                "max_iter": 100,
                "tol": 1e-8,
                "time_ms": elapsed_ms,
                "max_relative_residual": residual,
                "implementation": "scipy.sparse.linalg.eigsh (ARPACK Lanczos, which='LM')",
            }
        except Exception as exc:
            out["lanczos"] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
    elif symmetric:
        out["lanczos"] = {
            "status": "skipped_size_guard",
            "reason": f"eigsh guard rows<=12000; rows={rows}",
        }
    if rows <= 12000:
        try:
            t0 = time.perf_counter()
            vals, vecs = eigs(csr, k=k, which="LM", maxiter=100, tol=1e-8)
            elapsed_ms = (time.perf_counter() - t0) * 1000.0
            residuals = []
            for idx in range(vecs.shape[1]):
                v = vecs[:, idx]
                res = float(np.linalg.norm(csr @ v - vals[idx] * v))
                residuals.append(res)
            out["arnoldi"] = {
                "status": "ok",
                "k": int(k),
                "max_iter": 100,
                "tol": 1e-8,
                "time_ms": elapsed_ms,
                "max_absolute_residual": max(residuals) if residuals else 0.0,
                "implementation": "scipy.sparse.linalg.eigs (ARPACK implicitly restarted Arnoldi)",
            }
            out["restarted_arnoldi"] = {
                "status": "ok",
                "k": int(k),
                "max_iter": 100,
                "tol": 1e-8,
                "time_ms": elapsed_ms,
                "max_absolute_residual": max(residuals) if residuals else 0.0,
                "implementation": "SciPy eigs/ARPACK IRAM reference; no direct restarted-Arnoldi control API",
            }
        except Exception as exc:
            out["arnoldi"] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
            out["restarted_arnoldi"] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
    else:
        for key in ("arnoldi", "restarted_arnoldi"):
            out[key] = {
                "status": "skipped_size_guard",
                "reason": f"ARPACK eigenvalues guard rows<=12000; rows={rows}",
            }
    if symmetric and rows <= 4000:
        sigma = 0.0 if spd else 1.0
        try:
            t0 = time.perf_counter()
            vals, vecs = eigsh(csr, k=2, sigma=sigma, which="LM", maxiter=60, tol=1e-6)
            elapsed_ms = (time.perf_counter() - t0) * 1000.0
            residual = _eigen_residual_from_vectors(csr, vals, vecs)
            out["shift_invert"] = {
                "status": "ok",
                "sigma": sigma,
                "k": 2,
                "max_iter": 60,
                "tol": 1e-6,
                "time_ms": elapsed_ms,
                "max_relative_residual": residual,
                "implementation": "scipy.sparse.linalg.eigsh shift-invert mode (sigma=...)",
            }
        except Exception as exc:
            out["shift_invert"] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
    elif symmetric:
        out["shift_invert"] = {
            "status": "skipped_size_guard",
            "reason": f"shift-invert eigsh guard rows<=4000; rows={rows}",
        }
    if symmetric and spd and rows <= 12000:
        diag = csr.diagonal().astype(np.float64)
        if np.all(diag > 0) and np.all(np.isfinite(diag)):
            m_mat = sparse.diags(diag, format="csr")
            try:
                t0 = time.perf_counter()
                vals, vecs = eigsh(csr, k=2, M=m_mat, which="LM", maxiter=100, tol=1e-8)
                elapsed_ms = (time.perf_counter() - t0) * 1000.0
                residuals = []
                for idx in range(vecs.shape[1]):
                    v = vecs[:, idx]
                    lam = vals[idx]
                    res = float(np.linalg.norm(csr @ v - lam * (m_mat @ v)))
                    residuals.append(res)
                out["generalized"] = {
                    "status": "ok",
                    "k": 2,
                    "max_iter": 100,
                    "tol": 1e-8,
                    "time_ms": elapsed_ms,
                    "max_absolute_residual": max(residuals) if residuals else 0.0,
                    "m_matrix": "diagonal SPD M = diag(A_ii) derived from A",
                    "implementation": "scipy.sparse.linalg.eigsh(A, M=M) (ARPACK generalized Lanczos)",
                }
            except Exception as exc:
                out["generalized"] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
        else:
            out["generalized"] = {
                "status": "not_applicable",
                "reason": "diagonal M derivation failed (non-positive/zero diagonal)",
            }
    elif symmetric and spd:
        out["generalized"] = {
            "status": "skipped_size_guard",
            "reason": f"generalized eigsh guard rows<=12000; rows={rows}",
        }
    if rows <= 300:
        dense = csr.toarray()
        try:
            (t_mat, q_mat), elapsed_ms, peak = time_single(
                lambda: linalg.schur(dense, output="real", check_finite=False)
            )
            # Row sum residual: ||A Q - Q T||_F / ||A||_F
            res_norm = float(np.linalg.norm(dense @ q_mat - q_mat @ t_mat))
            scale = max(1.0, float(np.linalg.norm(dense)))
            out["real_schur"] = {
                "status": "ok",
                "time_ms": elapsed_ms,
                "memory_peak_bytes": peak,
                "decomposition_residual_norm": res_norm,
                "relative_decomposition_residual": res_norm / scale,
                "implementation": "scipy.linalg.schur(output='real') dense",
                "workspace_bytes_analytic": rows * rows * 16,
            }
        except Exception as exc:
            out["real_schur"] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
    else:
        out["real_schur"] = {
            "status": "skipped_size_guard",
            "reason": f"dense real Schur guard rows<=300; rows={rows}",
        }
    return out


def bandwidth_after(csr: sparse.csr_matrix, perm: np.ndarray) -> int:
    if csr.shape[0] != csr.shape[1]:
        return 0
    coo = csr.tocoo()
    inv = np.empty(csr.shape[0], dtype=np.int64)
    inv[perm] = np.arange(csr.shape[0], dtype=np.int64)
    return int(np.max(np.abs(inv[coo.row] - inv[coo.col]))) if coo.nnz else 0


def benchmark_ordering_a0(csr: sparse.csr_matrix, *, rows: int) -> dict[str, Any]:
    out: dict[str, Any] = {
        "rcm": {"status": "not_applicable"},
        "minimum_degree": {"status": "not_available"},
        "amd": {"status": "not_available"},
        "colamd": {"status": "not_available"},
    }
    if csr.shape[0] != csr.shape[1]:
        return {"status": "not_applicable", "reason": "ordering requires square matrix"}
    _, timing = sample_timing(
        lambda: reverse_cuthill_mckee(csr, symmetric_mode=False),
        target_ms=20.0,
        samples=3,
    )
    perm = reverse_cuthill_mckee(csr, symmetric_mode=False)
    before = bvs.matrix_bandwidth(csr)
    after = bandwidth_after(csr, perm)
    out["rcm"] = {
        "status": "ok",
        "timing": timing,
        "bandwidth_before": before,
        "bandwidth_after": after,
        "bandwidth_reduction_pct": (before - after) * 100.0 / before if before > 0 else 0.0,
        "implementation": "scipy.sparse.csgraph.reverse_cuthill_mckee(symmetric_mode=False)",
    }
    out["minimum_degree"] = {
        "status": "not_available",
        "reason": "SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below",
    }
    out["amd"] = {
        "status": "not_available",
        "reason": "SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scikit-sparse (not installed)",
    }
    if rows <= 4000:
        for name, spec in (
            ("colamd", "COLAMD"),
            ("amd", "MMD_AT_PLUS_A"),
        ):
            try:
                csc = csr.tocsc()
                lu, factor_ms, factor_peak = time_single(
                    lambda csc=csc, spec=spec: splu(csc, permc_spec=spec)
                )
                out[name] = {
                    "status": "proxy_superlu_factor",
                    "permc_spec": spec,
                    "factor_time_ms": factor_ms,
                    "factor_memory_peak_bytes": factor_peak,
                    "factor_nnz": int(lu.L.nnz + lu.U.nnz),
                    "note": "SciPy SuperLU factorization with requested column ordering as ordering/fill proxy; no standalone permutation API without private internals",
                }
            except Exception as exc:
                out[name] = {"status": "failed", "error": f"{type(exc).__name__}: {exc}"}
    return out


def benchmark_e2e_a0(
    csr: sparse.csr_matrix,
    path: Path,
    *,
    spd: bool,
    rows: int,
    load_ms: float,
    b: np.ndarray,
) -> dict[str, Any]:
    if csr.shape[0] != csr.shape[1]:
        return {
            "status": "not_applicable",
            "reason": "end-to-end solver pipeline scoped to square linear systems",
            "import_ms": load_ms,
        }
    if spd:
        precond, _ = _diag_inverse_operator(csr)
        def solve_fn() -> tuple[np.ndarray, int]:
            x, info = cg(csr, b, rtol=1e-8, atol=0.0, maxiter=200, M=precond)
            return x, int(info)
        method = "CG + Jacobi (tol=1e-8, maxiter=200)"
    else:
        restart = max(1, min(rows, 32))
        cycles = max(1, math.ceil(200 / restart))
        def solve_fn() -> tuple[np.ndarray, int]:
            x, info = gmres(
                csr, b, rtol=1e-8, atol=0.0, restart=restart, maxiter=cycles
            )
            return x, int(info)
        method = "GMRES(32) (tol=1e-8, maxiter=200 inner iterations)"
    try:
        (solution, info), solve_ms, solve_peak = time_single(solve_fn)
        b_norm = float(np.linalg.norm(b))
        residual = float(np.linalg.norm(b - csr @ solution) / b_norm) if b_norm > 0 else 0.0
        with tempfile.NamedTemporaryFile(suffix=".mtx", delete=False) as tmp:
            export_path = tmp.name
        try:
            t0 = time.perf_counter()
            mmwrite(export_path, csr)
            export_ms = (time.perf_counter() - t0) * 1000.0
        finally:
            try:
                os.remove(export_path)
            except OSError:
                pass
        return {
            "status": "ok",
            "method": method,
            "tol": 1e-8,
            "max_iter": 200,
            "import_ms": load_ms,
            "solve_time_ms": solve_ms,
            "solve_memory_peak_bytes": solve_peak,
            "solve_info": int(info),
            "solve_residual": residual if math.isfinite(residual) else None,
            "export_time_ms": export_ms,
            "stage_sum_latency_ms": load_ms + solve_ms + export_ms,
            "latency_note": "sum of measured mmread load, iterative solve and mmwrite export stages; no estimate added",
        }
    except Exception as exc:
        return {
            "status": "failed",
            "error": f"{type(exc).__name__}: {exc}",
            "import_ms": load_ms,
        }


def benchmark_matrix(entry: dict[str, Any], args: argparse.Namespace) -> dict[str, Any]:
    matrix_id = entry["id"]
    path = REPO_ROOT / entry["local_file"]
    if not path.exists():
        raise FileNotFoundError(
            f"{matrix_id}: missing {path}; run python tools/fetch_real_matrices.py --manifest test_data/arch_a0_manifest.json first"
        )
    t0 = time.perf_counter()
    csr = bvs.load_csr(path)
    load_ms = (time.perf_counter() - t0) * 1000.0
    rows, cols = int(csr.shape[0]), int(csr.shape[1])
    if rows != int(entry["rows"]) or cols != int(entry["cols"]):
        raise ValueError(
            f"{matrix_id}: shape {csr.shape} != manifest ({entry['rows']}, {entry['cols']})"
        )
    nnz = int(csr.nnz)
    if nnz != int(entry.get("expanded_nnz", nnz)):
        raise ValueError(
            f"{matrix_id}: nnz {nnz} != manifest expanded_nnz {entry.get('expanded_nnz')}"
        )
    x = bvs.deterministic_vector(cols).astype(np.float64)
    b = bvs.deterministic_vector(rows).astype(np.float64)
    expected = csr.dot(x)
    spmv = benchmark_spmv_a0(csr, x, expected, samples=args.samples)
    spgemm = benchmark_spgemm_a0(csr, samples=args.samples)
    if rows == cols:
        iterative = {
            "pcg": benchmark_pcg_a0(
                csr, b, positive_definite=bool(entry.get("positive_definite", False)), rows=rows
            ),
            "gmres": benchmark_gmres_a0(
                csr, b, positive_definite=bool(entry.get("positive_definite", False)), rows=rows
            ),
            "fgmres": benchmark_fgmres_a0(
                csr, positive_definite=bool(entry.get("positive_definite", False)), rows=rows
            ),
            "bicgstab": benchmark_bicgstab_a0(csr, b, rows=rows),
        }
    else:
        iterative = {
            "pcg": {"status": "not_applicable", "reason": "rectangular matrix"},
            "gmres": {"status": "not_applicable", "reason": "rectangular matrix"},
            "fgmres": {"status": "not_applicable", "reason": "rectangular matrix"},
            "bicgstab": {"status": "not_applicable", "reason": "rectangular matrix"},
        }
    direct = benchmark_direct_a0(
        csr,
        spd=bool(entry.get("positive_definite", False)),
        rows=rows,
    )
    eigen = benchmark_eigen_a0(
        csr,
        symmetric=bool(entry.get("symmetric", False)),
        spd=bool(entry.get("positive_definite", False)),
        rows=rows,
    )
    ordering = benchmark_ordering_a0(csr, rows=rows)
    e2e = benchmark_e2e_a0(
        csr,
        path,
        spd=bool(entry.get("positive_definite", False)),
        rows=rows,
        load_ms=load_ms,
        b=b,
    )
    return {
        "id": matrix_id,
        "category": entry.get("category"),
        "rows": rows,
        "cols": cols,
        "nnz": nnz,
        "symmetric": bool(entry.get("symmetric", False)),
        "positive_definite": bool(entry.get("positive_definite", False)),
        "load": {"time_ms": load_ms, "csr_storage_bytes": sparse_storage_bytes(csr)},
        "spmv": spmv,
        "spgemm": spgemm,
        "iterative": iterative,
        "direct": direct,
        "eigen": eigen,
        "ordering": ordering,
        "end_to_end": e2e,
        "process_memory": process_memory(),
    }


def environment_info() -> dict[str, Any]:
    suite_sparse = {
        "status": "not_installed",
        "detail": "scikit-sparse/sksparse not installed; SciPy sparse.linalg uses bundled SuperLU; no SuiteSparse CHOLMOD/UMFPACK binding available in this environment",
    }
    try:
        import sksparse  # type: ignore

        suite_sparse = {
            "status": "installed",
            "version": getattr(sksparse, "__version__", "unknown"),
        }
    except Exception:
        pass
    return {
        "python": platform.python_version(),
        "implementation": platform.python_implementation(),
        "platform": platform.platform(),
        "processor": platform.processor(),
        "cpu_count": os.cpu_count(),
        "scipy": scipy.__version__,
        "numpy": np.__version__,
        "suite_sparse": suite_sparse,
    }


def main() -> int:
    args = parse_args()
    manifest = bvs.load_manifest(args.manifest.resolve())
    entries: list[dict[str, Any]] = manifest["matrices"]
    if args.only:
        wanted = [item.strip() for item in args.only.split(",") if item.strip()]
        known = {entry["id"] for entry in entries}
        unknown = [item for item in wanted if item not in known]
        if unknown:
            print(f"error: unknown matrix id(s): {', '.join(unknown)}", file=sys.stderr)
            return 1
        wanted_set = set(wanted)
        entries = [entry for entry in entries if entry["id"] in wanted_set]
    results: list[dict[str, Any]] = []
    try:
        for entry in entries:
            matrix_result = benchmark_matrix(entry, args)
            results.append(matrix_result)
            print(
                f"{matrix_result['id']}: {matrix_result['rows']}x{matrix_result['cols']}, "
                f"{matrix_result['nnz']} nnz",
                flush=True,
            )
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    payload = {
        "schema_version": 1,
        "generated_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "engine": "SciPy",
        "environment": environment_info(),
        "notes": [
            "SciPy sparse has no SELL-C-sigma storage, no public flexible GMRES and no sparse Cholesky/LDLT without scikit-sparse; those entries are marked not_available.",
            "Memory peaks use tracemalloc (Python-visible) and are complemented by per-process Windows GetProcessMemoryInfo peak counters when running one matrix per process.",
            "Every timing is from a real local SciPy execution on the same machine; no estimates are substituted.",
        ],
        "matrices": results,
    }
    bvs.write_json_atomic(args.output.resolve(), payload)
    print(f"wrote {args.output.resolve()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
