#!/usr/bin/env python3
"""Benchmark real SuiteSparse matrices with SciPy as an independent oracle.

For every matrix in ``test_data/manifest_real.json`` this script records:

* SpMV timing (``timeit``) and a compact result fingerprint for comparison;
* Jacobi-preconditioned CG timing, convergence trajectory, and final residual
  for symmetric positive definite matrices (other categories are marked
  ``not_applicable`` because CG is not a valid solver for them);
* restarted GMRES timing, convergence trajectory, and final residual for
  non-SPD square matrices (SPD and rectangular entries are marked
  ``not_applicable``; the baseline uses restart=min(rows, 30), rtol/atol,
  total inner iteration budget, and SciPy callback_type="pr_norm");
* Reverse Cuthill-McKee ordering timing and bandwidth before/after for square
  matrices;
* Python-visible peak allocations measured with ``tracemalloc``.

The output is written to ``test_data/scipy_baseline.json``.
"""

from __future__ import annotations

import argparse
import gc
import json
import math
import os
import platform
import statistics
import sys
import tempfile
import timeit
import tracemalloc
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

import numpy as np
import scipy
from scipy import sparse
from scipy.io import mmread
from scipy.sparse.csgraph import reverse_cuthill_mckee
from scipy.sparse.linalg import LinearOperator, cg, gmres


REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = REPO_ROOT / "test_data" / "manifest_real.json"
DEFAULT_OUTPUT = REPO_ROOT / "test_data" / "scipy_baseline.json"
VECTOR_FORMULA = "x[i] = (i % 5) - 2"
SAMPLE_COUNT = 16
REQUIRED_CATEGORIES = {
    "spd",
    "symmetric_indefinite",
    "nonsymmetric",
    "rectangular",
}
ALLOWED_APPLICABLE_SOLVERS = {"pcg", "gmres"}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--manifest",
        type=Path,
        default=DEFAULT_MANIFEST,
        help=f"matrix manifest path (default: {DEFAULT_MANIFEST})",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=DEFAULT_OUTPUT,
        help=f"baseline JSON output path (default: {DEFAULT_OUTPUT})",
    )
    parser.add_argument(
        "--only",
        help="comma-separated matrix ids to benchmark (default: all)",
    )
    parser.add_argument(
        "--spmv-target-ops",
        type=int,
        default=50_000_000,
        help="approximate multiply-adds per SpMV timing repeat (default: 50000000)",
    )
    parser.add_argument(
        "--pcg-rtol",
        type=float,
        default=1.0e-8,
        help="relative residual tolerance for Jacobi PCG (default: 1e-8)",
    )
    parser.add_argument(
        "--pcg-max-iter",
        type=int,
        default=3000,
        help="maximum PCG iterations (default: 3000)",
    )
    parser.add_argument(
        "--gmres-rtol",
        type=float,
        default=1.0e-8,
        help="relative residual tolerance for restarted GMRES (default: 1e-8)",
    )
    parser.add_argument(
        "--gmres-atol",
        type=float,
        default=0.0,
        help="absolute residual tolerance for SciPy gmres (default: 0.0)",
    )
    parser.add_argument(
        "--gmres-restart",
        type=int,
        default=30,
        help="restart cycle cap; effective restart is min(rows, cap) (default: 30)",
    )
    parser.add_argument(
        "--gmres-max-iter",
        type=int,
        default=300,
        help=(
            "total inner Arnoldi iteration budget for GMRES (default: 300); "
            "SciPy maxiter cycles = ceil(budget / restart)"
        ),
    )
    return parser.parse_args()


def load_manifest(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as handle:
        manifest = json.load(handle)
    entries = manifest.get("matrices")
    if not isinstance(entries, list) or not entries:
        raise ValueError("manifest is missing a non-empty 'matrices' array")
    seen: set[str] = set()
    for index, entry in enumerate(entries):
        if not isinstance(entry, dict):
            raise ValueError(f"manifest matrices[{index}] must be an object")
        for field in ("id", "group", "name", "category", "local_file"):
            value = entry.get(field)
            if not isinstance(value, str) or not value:
                raise ValueError(
                    f"manifest matrices[{index}] is missing string field '{field}'"
                )
        if entry["id"] in seen:
            raise ValueError(f"duplicate matrix id in manifest: {entry['id']}")
        seen.add(entry["id"])
        if entry["category"] not in REQUIRED_CATEGORIES:
            raise ValueError(
                f"manifest {entry['id']}: unsupported category {entry['category']!r}"
            )
        solvers = entry.get("applicable_solvers")
        if not isinstance(solvers, list) or not all(
            isinstance(item, str) for item in solvers
        ):
            raise ValueError(
                f"manifest {entry['id']}: missing string array 'applicable_solvers'"
            )
        if any(item not in ALLOWED_APPLICABLE_SOLVERS for item in solvers):
            raise ValueError(
                f"manifest {entry['id']}: unsupported applicable solver annotation"
            )
    return manifest


def deterministic_vector(size: int) -> np.ndarray:
    indices = np.arange(size, dtype=np.int64)
    return ((indices % 5) - 2).astype(np.float64)


def load_csr(path: Path) -> sparse.csr_matrix:
    matrix = mmread(path, spmatrix=True)
    if sparse.issparse(matrix):
        csr = matrix.tocsr().astype(np.float64, copy=False)
    else:
        csr = sparse.csr_matrix(np.asarray(matrix, dtype=np.float64))
    csr.sum_duplicates()
    csr.sort_indices()
    return csr


def sample_indices(length: int, count: int = SAMPLE_COUNT) -> list[int]:
    if length <= 0:
        return []
    actual = min(count, length)
    if actual == 1:
        return [0]
    return [(i * (length - 1)) // (actual - 1) for i in range(actual)]


def vector_fingerprint(values: np.ndarray) -> dict[str, Any]:
    array = np.asarray(values, dtype=np.float64)
    if not np.all(np.isfinite(array)):
        return {
            "finite": False,
            "sum": None,
            "norm2": None,
            "samples": [],
        }
    norm2 = float(np.linalg.norm(array)) if array.size else 0.0
    return {
        "finite": True,
        "sum": float(np.sum(array, dtype=np.float64)),
        "norm2": norm2,
        "samples": [
            {"index": index, "value": float(array[index])}
            for index in sample_indices(array.size)
        ],
    }


def row_nnz_statistics(csr: sparse.csr_matrix) -> dict[str, Any]:
    row_nnz = np.diff(csr.indptr).astype(np.float64)
    if row_nnz.size == 0:
        return {
            "min": 0,
            "max": 0,
            "mean": 0.0,
            "std": 0.0,
            "cv": 0.0,
        }
    mean = float(np.mean(row_nnz))
    std = float(np.std(row_nnz))
    return {
        "min": int(np.min(row_nnz)),
        "max": int(np.max(row_nnz)),
        "mean": mean,
        "std": std,
        "cv": float(std / mean) if mean > 0.0 else 0.0,
    }


def matrix_bandwidth(csr: sparse.csr_matrix, perm: np.ndarray | None = None) -> int:
    if csr.nnz == 0:
        return 0
    if csr.shape[0] != csr.shape[1]:
        raise ValueError("bandwidth is only defined for square matrices")
    row_counts = np.diff(csr.indptr)
    rows = np.repeat(np.arange(csr.shape[0], dtype=np.int64), row_counts)
    cols = csr.indices.astype(np.int64, copy=False)
    if perm is None:
        return int(np.max(np.abs(rows - cols)))
    inverse = np.empty(csr.shape[0], dtype=np.int64)
    inverse[perm] = np.arange(csr.shape[0], dtype=np.int64)
    return int(np.max(np.abs(inverse[rows] - inverse[cols])))


def time_call(
    fn: Callable[[], Any],
    *,
    number: int,
    repeat: int,
) -> tuple[float, float, float]:
    timings = timeit.repeat(fn, repeat=repeat, number=number)
    per_call_ms = [value * 1000.0 / number for value in timings]
    return (
        float(statistics.median(per_call_ms)),
        float(min(per_call_ms)),
        float(max(per_call_ms)),
    )


def measure_peak_bytes(fn: Callable[[], Any]) -> tuple[Any, int]:
    gc.collect()
    tracemalloc.start()
    try:
        result = fn()
        _, peak = tracemalloc.get_traced_memory()
    finally:
        tracemalloc.stop()
    return result, int(peak)


def downsample_history(
    history: list[float],
    total_iterations: int,
    max_points: int = 256,
) -> dict[str, Any]:
    total = len(history)
    if total == 0:
        return {
            "total_iterations": total_iterations,
            "sampled": False,
            "points": [],
        }
    if total <= max_points:
        indices = list(range(total))
    else:
        indices = sorted(
            {round(i * (total - 1) / (max_points - 1)) for i in range(max_points)}
        )
    return {
        "total_iterations": total_iterations,
        "sampled": total > max_points,
        "points": [
            {"iteration": index, "relative_residual": float(history[index])}
            for index in indices
        ],
    }


def benchmark_spmv(
    csr: sparse.csr_matrix,
    x: np.ndarray,
    target_ops: int,
) -> dict[str, Any]:
    warmup = csr @ x
    if not np.all(np.isfinite(warmup)):
        return {"status": "non_finite"}

    number = max(3, min(200, int(target_ops // max(csr.nnz, 1))))
    for _ in range(2):
        csr @ x
    median_ms, min_ms, max_ms = time_call(
        lambda: csr @ x,
        number=number,
        repeat=5,
    )
    result, peak = measure_peak_bytes(lambda: csr @ x)
    return {
        "status": "ok",
        "time_ms": median_ms,
        "time_min_ms": min_ms,
        "time_max_ms": max_ms,
        "repeats": number,
        "timer_repeats": 5,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
        "fingerprint": vector_fingerprint(result),
    }


def benchmark_pcg(
    csr: sparse.csr_matrix,
    b: np.ndarray,
    *,
    rtol: float,
    max_iter: int,
    positive_definite: bool,
) -> dict[str, Any]:
    if csr.shape[0] != csr.shape[1]:
        return {
            "status": "not_applicable",
            "reason": "PCG requires a square symmetric positive definite matrix; matrix is rectangular",
        }
    if not positive_definite:
        return {
            "status": "not_applicable",
            "reason": "PCG requires a symmetric positive definite matrix; manifest marks this matrix as non-SPD",
        }

    diagonal = csr.diagonal().astype(np.float64, copy=True)
    if diagonal.size == 0 or np.any(~np.isfinite(diagonal)) or np.any(diagonal == 0.0):
        return {
            "status": "not_applicable",
            "reason": "Jacobi preconditioner requires finite, nonzero diagonal entries",
        }
    inverse_diagonal = 1.0 / diagonal
    preconditioner = LinearOperator(
        csr.shape,
        matvec=lambda vector: inverse_diagonal * vector,
        dtype=np.float64,
    )
    b = np.asarray(b, dtype=np.float64)
    b_norm = float(np.linalg.norm(b))
    if b_norm == 0.0:
        return {
            "status": "not_applicable",
            "reason": "right-hand side has zero norm",
        }

    history: list[float] = [1.0]
    iteration_count = 0

    def record_residual(xk: np.ndarray) -> None:
        nonlocal iteration_count
        iteration_count += 1
        residual = b - csr @ xk
        history.append(float(np.linalg.norm(residual) / b_norm))

    solution, info = cg(
        csr,
        b,
        rtol=rtol,
        atol=0.0,
        maxiter=max_iter,
        M=preconditioner,
        callback=record_residual,
    )
    final_residual = float(np.linalg.norm(b - csr @ solution) / b_norm)
    if iteration_count == 0:
        history.append(final_residual)
    elif math.isfinite(final_residual):
        history[-1] = final_residual
    finite_residual = math.isfinite(final_residual)
    converged = info == 0 and finite_residual

    for _ in range(2):
        cg(
            csr,
            b,
            rtol=rtol,
            atol=0.0,
            maxiter=max_iter,
            M=preconditioner,
        )
    median_ms, min_ms, max_ms = time_call(
        lambda: cg(
            csr,
            b,
            rtol=rtol,
            atol=0.0,
            maxiter=max_iter,
            M=preconditioner,
        ),
        number=1,
        repeat=3,
    )
    _, peak = measure_peak_bytes(
        lambda: cg(
            csr,
            b,
            rtol=rtol,
            atol=0.0,
            maxiter=max_iter,
            M=preconditioner,
        )
    )

    return {
        "status": "ok" if converged else "not_converged",
        "converged": converged,
        "info": int(info),
        "iterations": iteration_count,
        "time_ms": median_ms,
        "time_min_ms": min_ms,
        "time_max_ms": max_ms,
        "timer_repeats": 3,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
        "rtol": rtol,
        "atol": 0.0,
        "preconditioner": "jacobi",
        "final_relative_residual": final_residual if finite_residual else None,
        "trajectory": downsample_history(history, iteration_count),
        "solution_fingerprint": vector_fingerprint(solution),
    }


def benchmark_gmres(
    csr: sparse.csr_matrix,
    b: np.ndarray,
    *,
    rtol: float,
    atol: float,
    restart_cap: int,
    max_iter: int,
    positive_definite: bool,
) -> dict[str, Any]:
    """Benchmark restarted GMRES with SciPy callback_type='pr_norm'.

    Alignment with MoonBit ``gmres_solve_with_callback``:
    * restart is ``min(rows, restart_cap)`` on both sides;
    * ``max_iter`` is a total inner Arnoldi iteration budget; SciPy's
      ``maxiter`` counts restart cycles when callback_type='pr_norm', so it is
      set to ``ceil(max_iter / restart)``;
    * MoonBit uses relative ``tol`` only, matching SciPy ``rtol`` with
      ``atol=0.0``;
    * SciPy callback_type='pr_norm' is called after each inner iteration with
      the relative residual norm. We prepend iteration 0 with 1.0 and count
      total inner Arnoldi iterations so the trajectory matches MoonBit's
      iteration 0 + 1-based Givens residual estimate trajectory.
    """
    if csr.shape[0] != csr.shape[1]:
        return {
            "status": "not_applicable",
            "reason": "GMRES requires a square matrix; matrix is rectangular",
        }
    if positive_definite:
        return {
            "status": "not_applicable",
            "reason": "GMRES baseline is scoped to non-SPD square matrices; SPD matrices use PCG",
        }
    if rtol <= 0.0 or atol < 0.0 or restart_cap <= 0 or max_iter <= 0:
        raise ValueError("invalid GMRES tolerance, restart, or max_iter argument")
    n = int(csr.shape[0])
    restart = min(n, restart_cap) if n > 0 else 1
    restart = max(1, restart)
    max_iter_cycles = max(1, math.ceil(max_iter / restart))
    b = np.asarray(b, dtype=np.float64)
    b_norm = float(np.linalg.norm(b))
    if b_norm == 0.0:
        return {
            "status": "not_applicable",
            "reason": "right-hand side has zero norm",
        }

    history: list[float] = [1.0]
    iteration_count = 0

    def record_relative_residual(relative_residual: float) -> None:
        nonlocal iteration_count
        iteration_count += 1
        history.append(float(relative_residual))

    solution, info = gmres(
        csr,
        b,
        rtol=rtol,
        atol=atol,
        restart=restart,
        maxiter=max_iter_cycles,
        callback=record_relative_residual,
        callback_type="pr_norm",
    )
    final_residual = float(np.linalg.norm(b - csr @ solution) / b_norm)
    finite_residual = math.isfinite(final_residual)
    converged = int(info) == 0 and finite_residual

    for _ in range(2):
        gmres(
            csr,
            b,
            rtol=rtol,
            atol=atol,
            restart=restart,
            maxiter=max_iter_cycles,
        )
    median_ms, min_ms, max_ms = time_call(
        lambda: gmres(
            csr,
            b,
            rtol=rtol,
            atol=atol,
            restart=restart,
            maxiter=max_iter_cycles,
        ),
        number=1,
        repeat=3,
    )
    _, peak = measure_peak_bytes(
        lambda: gmres(
            csr,
            b,
            rtol=rtol,
            atol=atol,
            restart=restart,
            maxiter=max_iter_cycles,
        )
    )
    restart_cycles = math.ceil(iteration_count / restart) if iteration_count > 0 else 0
    return {
        "status": "ok" if converged else ("not_converged" if finite_residual else "failed"),
        "converged": converged,
        "info": int(info),
        "iterations": iteration_count,
        "restart_cycles": restart_cycles,
        "time_ms": median_ms,
        "time_min_ms": min_ms,
        "time_max_ms": max_ms,
        "timer_repeats": 3,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
        "rtol": rtol,
        "atol": atol,
        "tol": rtol,
        "restart": restart,
        "max_iter": max_iter,
        "max_iter_cycles": max_iter_cycles,
        "max_iter_unit": "total_inner_iterations",
        "callback_type": "pr_norm",
        "final_relative_residual": final_residual if finite_residual else None,
        "residual_source": "true_residual",
        "trajectory": downsample_history(history, iteration_count),
        "solution_fingerprint": vector_fingerprint(solution),
    }


def benchmark_rcm(csr: sparse.csr_matrix) -> dict[str, Any]:
    if csr.shape[0] != csr.shape[1]:
        return {
            "status": "not_applicable",
            "reason": "RCM ordering is defined for square matrices; matrix is rectangular",
        }
    bandwidth_before = matrix_bandwidth(csr)
    perm = reverse_cuthill_mckee(csr, symmetric_mode=False)
    if perm.shape != (csr.shape[0],):
        return {
            "status": "failed",
            "reason": "reverse_cuthill_mckee returned an unexpected permutation length",
        }
    bandwidth_after = matrix_bandwidth(csr, perm)
    number = max(1, min(20, int(10_000_000 // max(csr.nnz, 1))))
    for _ in range(2):
        reverse_cuthill_mckee(csr, symmetric_mode=False)
    median_ms, min_ms, max_ms = time_call(
        lambda: reverse_cuthill_mckee(csr, symmetric_mode=False),
        number=number,
        repeat=3,
    )
    _, peak = measure_peak_bytes(
        lambda: reverse_cuthill_mckee(csr, symmetric_mode=False)
    )
    return {
        "status": "ok",
        "time_ms": median_ms,
        "time_min_ms": min_ms,
        "time_max_ms": max_ms,
        "repeats": number,
        "timer_repeats": 3,
        "memory_peak_bytes": peak,
        "memory_method": "tracemalloc",
        "symmetric_mode": False,
        "bandwidth_before": bandwidth_before,
        "bandwidth_after": bandwidth_after,
    }


def benchmark_matrix(entry: dict[str, Any], args: argparse.Namespace) -> dict[str, Any]:
    matrix_id = entry["id"]
    path = REPO_ROOT / entry["local_file"]
    if not path.exists():
        raise FileNotFoundError(
            f"{matrix_id}: missing {path}; run python tools/fetch_real_matrices.py first"
        )

    csr = load_csr(path)
    manifest_rows = entry.get("rows")
    manifest_cols = entry.get("cols")
    manifest_nnz = entry.get("expanded_nnz")
    if (
        manifest_rows is not None
        and (int(csr.shape[0]) != int(manifest_rows) or int(csr.shape[1]) != int(manifest_cols))
    ):
        raise ValueError(
            f"{matrix_id}: shape {csr.shape} does not match manifest "
            f"({manifest_rows}, {manifest_cols})"
        )
    if manifest_nnz is not None and int(csr.nnz) != int(manifest_nnz):
        raise ValueError(
            f"{matrix_id}: nnz {csr.nnz} does not match manifest expanded_nnz {manifest_nnz}"
        )
    x = deterministic_vector(csr.shape[1])
    b = deterministic_vector(csr.shape[0])
    print(
        f"{matrix_id}: {csr.shape[0]}x{csr.shape[1]}, {csr.nnz} nnz, "
        f"category={entry.get('category')}",
        flush=True,
    )

    spmv = benchmark_spmv(csr, x, args.spmv_target_ops)
    print(f"  spmv: {spmv.get('time_ms', float('nan')):.3f} ms", flush=True)

    pcg_result = benchmark_pcg(
        csr,
        b,
        rtol=args.pcg_rtol,
        max_iter=args.pcg_max_iter,
        positive_definite=bool(entry.get("positive_definite", False)),
    )
    if pcg_result["status"] == "ok" or pcg_result["status"] == "not_converged":
        print(
            f"  pcg: status={pcg_result['status']} iters={pcg_result['iterations']} "
            f"time={pcg_result['time_ms']:.3f} ms "
            f"rel={pcg_result['final_relative_residual']:.3e}",
            flush=True,
        )
    else:
        print(f"  pcg: {pcg_result['status']}", flush=True)

    gmres_result = benchmark_gmres(
        csr,
        b,
        rtol=args.gmres_rtol,
        atol=args.gmres_atol,
        restart_cap=args.gmres_restart,
        max_iter=args.gmres_max_iter,
        positive_definite=bool(entry.get("positive_definite", False)),
    )
    if gmres_result["status"] in ("ok", "not_converged"):
        print(
            f"  gmres: status={gmres_result['status']} "
            f"iters={gmres_result['iterations']} "
            f"cycles={gmres_result['restart_cycles']} "
            f"time={gmres_result['time_ms']:.3f} ms "
            f"rel={gmres_result['final_relative_residual']:.3e}",
            flush=True,
        )
    else:
        print(f"  gmres: {gmres_result['status']}", flush=True)

    rcm_result = benchmark_rcm(csr)
    if rcm_result["status"] == "ok":
        print(
            f"  rcm: time={rcm_result['time_ms']:.3f} ms "
            f"bandwidth {rcm_result['bandwidth_before']} -> "
            f"{rcm_result['bandwidth_after']}",
            flush=True,
        )
    else:
        print(f"  rcm: {rcm_result['status']}", flush=True)

    return {
        "id": matrix_id,
        "group": entry.get("group"),
        "name": entry.get("name"),
        "category": entry.get("category"),
        "rows": int(csr.shape[0]),
        "cols": int(csr.shape[1]),
        "nnz": int(csr.nnz),
        "symmetric": bool(entry.get("symmetric", False)),
        "positive_definite": bool(entry.get("positive_definite", False)),
        "applicable_solvers": list(entry.get("applicable_solvers", [])),
        "row_nnz_stats": row_nnz_statistics(csr),
        "spmv": spmv,
        "pcg": pcg_result,
        "gmres": gmres_result,
        "rcm": rcm_result,
    }


def write_json_atomic(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            "w",
            encoding="utf-8",
            newline="\n",
            dir=path.parent,
            prefix=path.name + ".",
            suffix=".tmp",
            delete=False,
        ) as handle:
            tmp_path = Path(handle.name)
            json.dump(payload, handle, indent=2, ensure_ascii=False, allow_nan=False)
            handle.write("\n")
        os.replace(tmp_path, path)
    except Exception:
        if tmp_path is not None:
            tmp_path.unlink(missing_ok=True)
        raise


def main() -> int:
    args = parse_args()
    manifest = load_manifest(args.manifest.resolve())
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
            results.append(benchmark_matrix(entry, args))
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    payload = {
        "schema_version": 1,
        "generated_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "engine": "SciPy",
        "vector_formula": VECTOR_FORMULA,
        "environment": {
            "python": platform.python_version(),
            "implementation": platform.python_implementation(),
            "platform": platform.platform(),
            "machine": platform.machine(),
            "processor": platform.processor(),
            "cpu_count": os.cpu_count(),
            "scipy": scipy.__version__,
            "numpy": np.__version__,
        },
        "spmv": {
            "target_ops": args.spmv_target_ops,
            "timer": "timeit.repeat",
        },
        "pcg": {
            "rtol": args.pcg_rtol,
            "atol": 0.0,
            "max_iter": args.pcg_max_iter,
            "preconditioner": "jacobi",
            "stopping_rule": "||r|| <= rtol * ||b||",
        },
        "gmres": {
            "rtol": args.gmres_rtol,
            "atol": args.gmres_atol,
            "tol": args.gmres_rtol,
            "restart": "min(rows, 30)",
            "restart_cap": args.gmres_restart,
            "max_iter": args.gmres_max_iter,
            "max_iter_unit": "total_inner_iterations",
            "max_iter_cycles": "ceil(max_iter / restart)",
            "callback_type": "pr_norm",
            "stopping_rule": "norm(b - A @ x) <= max(rtol * norm(b), atol)",
            "iteration_counting": (
                "SciPy callback_type='pr_norm' is called after each inner Arnoldi "
                "iteration; baseline prepends iteration 0 with relative_residual=1.0 "
                "and reports total inner Arnoldi iterations (restart cycles are "
                "ceil(iterations / restart)) to align with MoonBit "
                "gmres_solve_with_callback"
            ),
            "residual_note": (
                "trajectory points use SciPy pr_norm / MoonBit Givens-updated "
                "relative residual estimates; final_relative_residual is the true "
                "norm(b - A @ x) / norm(b) residual"
            ),
        },
        "rcm": {
            "function": "scipy.sparse.csgraph.reverse_cuthill_mckee",
            "symmetric_mode": False,
        },
        "memory": {
            "method": "tracemalloc",
            "note": "Peak Python-visible allocation observed during one operation; C/Fortran scratch memory that bypasses Python/NumPy allocators may not be fully captured.",
        },
        "matrices": results,
    }
    output_path = args.output.resolve()
    write_json_atomic(output_path, payload)
    print(f"wrote {output_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
