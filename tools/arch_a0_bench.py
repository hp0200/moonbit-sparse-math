#!/usr/bin/env python3
"""Architecture A0 end-to-end profiler driver.

Runs the MoonBit native profiling runner per matrix (one process per matrix so
that process peak memory is attributable), runs the SciPy A0 baseline on the
same matrices, optionally runs the Wasm release runner, records the machine /
toolchain environment and finally regenerates ``docs/ARCH_A0_BASELINE.md``.

All measurements are real executions; no numbers are estimated.  A deterministic
synthetic supplement (diagonal-scaled SPD tridiagonal and block-4 SPD) is added
to the real SuiteSparse set to exercise Jacobi iteration blow-up and block
structure; it is clearly tagged as synthetic in the report.
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import platform
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = REPO_ROOT / "test_data" / "arch_a0_manifest.json"
DEFAULT_NATIVE = REPO_ROOT / "test_data" / "arch_a0_native_baseline.json"
DEFAULT_SCIPY = REPO_ROOT / "test_data" / "arch_a0_scipy_baseline.json"
DEFAULT_WASM = REPO_ROOT / "test_data" / "arch_a0_wasm_baseline.json"
DEFAULT_ENV = REPO_ROOT / "test_data" / "arch_a0_environment.json"
RUNTIME_MANIFEST = REPO_ROOT / "test_data" / "real" / "_a0_runtime_manifest.json"

SYNTHETIC = [
    {
        "id": "synth_spd_tridiag_scaled",
        "group": "A0_synthetic",
        "name": "synth_spd_tridiag_scaled",
        "category": "spd",
        "description": "Synthetic extreme SPD diagonal-scaled tridiagonal (D*(tridiag 2,-1)*D, D_i=10^(3*i/(n-1)), n=2048); supplement for Jacobi PCG iteration explosion and ill-conditioning.",
        "rows": 2048,
        "cols": 2048,
        "symmetric": True,
        "positive_definite": True,
        "applicable_solvers": ["pcg"],
        "local_file": "test_data/real/synth_spd_tridiag_scaled.mtx",
        "tags": ["synthetic", "spd", "ill_conditioned", "extreme"],
    },
    {
        "id": "synth_block4_spd",
        "group": "A0_synthetic",
        "name": "synth_block4_spd",
        "category": "spd",
        "description": "Synthetic block-diagonal SPD with 256 dense 4x4 SPD blocks (n=1024, nnz=4096); supplement for block-structured storage and SpMV/SpGEMM behavior.",
        "rows": 1024,
        "cols": 1024,
        "symmetric": True,
        "positive_definite": True,
        "applicable_solvers": ["pcg"],
        "local_file": "test_data/real/synth_block4_spd.mtx",
        "tags": ["synthetic", "spd", "block_structure"],
    },
]


def log(msg: str) -> None:
    line = f"[arch-a0] {msg}"
    print(line, flush=True)
    try:
        log_path = REPO_ROOT / "test_data" / "arch_a0_bench.log"
        log_path.parent.mkdir(parents=True, exist_ok=True)
        with log_path.open("a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    except OSError:
        pass


def write_text_atomic(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(text, encoding="utf-8", newline="\n")
    os.replace(tmp, path)


def write_json_atomic(path: Path, payload: Any) -> None:
    write_text_atomic(path, json.dumps(payload, indent=2, ensure_ascii=False, allow_nan=False) + "\n")


def read_json_optional(path: Path) -> dict[str, Any] | None:
    if not path.exists():
        return None
    return json.loads(path.read_text(encoding="utf-8"))


def ensure_synthetic_matrices() -> list[dict[str, Any]]:
    """Create deterministic synthetic extreme matrices in test_data/real."""
    out_dir = REPO_ROOT / "test_data" / "real"
    out_dir.mkdir(parents=True, exist_ok=True)
    entries: list[dict[str, Any]] = []
    # 1) diagonal-scaled SPD tridiagonal
    path = out_dir / "synth_spd_tridiag_scaled.mtx"
    n = 2048
    if not path.exists():
        lines = ["%%MatrixMarket matrix coordinate real general", f"{n} {n} {3*n-2}"]
        scale = [10.0 ** (3.0 * i / (n - 1)) for i in range(n)]
        for i in range(n):
            diag = 2.0 * scale[i] * scale[i]
            lines.append(f"{i+1} {i+1} {diag:.17g}")
            if i + 1 < n:
                off = -scale[i] * scale[i + 1]
                lines.append(f"{i+1} {i+2} {off:.17g}")
                lines.append(f"{i+2} {i+1} {off:.17g}")
        write_text_atomic(path, "\n".join(lines) + "\n")
    entry = dict(SYNTHETIC[0])
    entry["expanded_nnz"] = 3 * n - 2
    entry["stored_nnz"] = 3 * n - 2
    entries.append(entry)
    # 2) block diagonal SPD 4x4 blocks
    path = out_dir / "synth_block4_spd.mtx"
    block_count = 256
    block_size = 4
    n = block_count * block_size
    nnz = block_count * block_size * block_size
    if not path.exists():
        lines = ["%%MatrixMarket matrix coordinate real general", f"{n} {n} {nnz}"]
        for b in range(block_count):
            for r in range(block_size):
                for c in range(block_size):
                    value = (10.0 + 0.1 * b) if r == c else (1.0 if abs(r - c) == 1 else 0.25)
                    lines.append(f"{b*block_size+r+1} {b*block_size+c+1} {value:.17g}")
        write_text_atomic(path, "\n".join(lines) + "\n")
    entry2 = dict(SYNTHETIC[1])
    entry2["expanded_nnz"] = nnz
    entry2["stored_nnz"] = nnz
    entries.append(entry2)
    return entries


def load_manifest(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def build_runtime_manifest(real_manifest: dict[str, Any], include_synthetic: bool) -> tuple[Path, list[dict[str, Any]]]:
    entries = list(real_manifest.get("matrices", []))
    if include_synthetic:
        entries.extend(ensure_synthetic_matrices())
    runtime = dict(real_manifest)
    runtime["matrices"] = entries
    write_json_atomic(RUNTIME_MANIFEST, runtime)
    return RUNTIME_MANIFEST, entries


def run_capture(argv: list[str], *, cwd: Path = REPO_ROOT, timeout: float | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        argv,
        cwd=str(cwd),
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        timeout=timeout,
    )


def memory_total_bytes() -> int | None:
    if os.name == "nt":
        try:
            class MEMORYSTATUSEX(ctypes.Structure):
                _fields_ = [
                    ("dwLength", ctypes.c_ulong),
                    ("dwMemoryLoad", ctypes.c_ulong),
                    ("ullTotalPhys", ctypes.c_ulonglong),
                    ("ullAvailPhys", ctypes.c_ulonglong),
                    ("ullTotalPageFile", ctypes.c_ulonglong),
                    ("ullAvailPageFile", ctypes.c_ulonglong),
                    ("ullTotalVirtual", ctypes.c_ulonglong),
                    ("ullAvailVirtual", ctypes.c_ulonglong),
                    ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
                ]
            status = MEMORYSTATUSEX()
            status.dwLength = ctypes.sizeof(status)
            if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status)):
                return int(status.ullTotalPhys)
        except Exception:
            return None
    return None


def collect_environment(manifest: dict[str, Any], matrices: list[dict[str, Any]]) -> dict[str, Any]:
    def git(args: list[str]) -> str:
        try:
            res = run_capture(["git"] + args, timeout=30)
            return res.stdout.strip() if res.returncode == 0 else res.stderr.strip()
        except Exception as exc:
            return f"ERROR: {exc}"

    moon_version = ""
    try:
        res = run_capture(["moon", "version", "--all"], timeout=30)
        moon_version = (res.stdout + res.stderr).strip()
    except Exception as exc:
        moon_version = f"ERROR: {exc}"
    compiler_probe = ""
    for cmd in (["clang", "--version"], ["gcc", "--version"], ["zig", "version"]):
        try:
            res = run_capture(cmd, timeout=20)
            if res.returncode == 0:
                compiler_probe = f"{' '.join(cmd)}: {res.stdout.splitlines()[0] if res.stdout else res.stderr.splitlines()[0]}"
                break
        except Exception:
            continue
    # Prefer the compiler recorded by the native baseline if probe unavailable.
    compiler = compiler_probe
    try:
        existing = read_json_optional(REPO_ROOT / "test_data" / "native_baseline.json")
        if existing and existing.get("compiler"):
            compiler = str(existing["compiler"])
    except Exception:
        pass
    try:
        import numpy as np
        import scipy

        scipy_version = scipy.__version__
        numpy_version = np.__version__
    except Exception:
        scipy_version = "unknown"
        numpy_version = "unknown"
    suite_sparse = {"status": "not_installed", "detail": "sksparse/scikit-sparse not importable; SciPy uses bundled SuperLU; no SuiteSparse CHOLMOD/UMFPACK bindings"}
    try:
        import sksparse  # type: ignore

        suite_sparse = {"status": "installed", "version": getattr(sksparse, "__version__", "unknown")}
    except Exception:
        pass
    env_vars = {
        key: os.environ.get(key)
        for key in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "NUMBER_OF_PROCESSORS", "PROCESSOR_IDENTIFIER")
        if os.environ.get(key) is not None
    }
    return {
        "collected_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "git": {
            "branch": git(["branch", "--show-current"]),
            "head": git(["rev-parse", "HEAD"]),
            "log_main": git(["log", "-1", "--oneline"]),
            "status_short": git(["status", "--short"]),
        },
        "moon_version_all": moon_version,
        "os": platform.platform(),
        "os_system": platform.system(),
        "os_release": platform.release(),
        "machine": platform.machine(),
        "processor": platform.processor(),
        "cpu_count_logical": os.cpu_count(),
        "ram_total_bytes": memory_total_bytes(),
        "python": platform.python_version(),
        "numpy": numpy_version,
        "scipy": scipy_version,
        "suite_sparse": suite_sparse,
        "native_compiler": compiler,
        "thread_env": env_vars,
        "matrix_manifest": str(manifest.get("source", "")),
        "matrix_ids": [entry["id"] for entry in matrices],
    }


def run_runner_json(
    argv: list[str],
    *,
    timeout: float | None,
    label: str,
) -> dict[str, Any]:
    started = time.time()
    res = run_capture(argv, timeout=timeout)
    if res.returncode != 0:
        raise RuntimeError(
            f"{label} failed (exit={res.returncode}):\nSTDOUT:\n{res.stdout[-3000:]}\nSTDERR:\n{res.stderr[-3000:]}"
        )
    try:
        payload = json.loads(res.stdout)
    except json.JSONDecodeError as exc:
        raise RuntimeError(
            f"{label} did not return JSON ({exc}); stdout head={res.stdout[:1000]!r}, stderr={res.stderr[:1000]!r}"
        ) from exc
    log(f"{label}: {time.time() - started:.1f}s")
    return payload


def merge_native_baseline(
    existing: dict[str, Any] | None,
    matrix_payload: dict[str, Any],
    matrix_id: str,
    run_meta: dict[str, Any],
) -> dict[str, Any]:
    payload = existing or {
        "schema_version": 1,
        "engine": "MoonBit",
        "target": "native",
        "build": "release",
        "runner": "moon run harness/arch_a0_runner --target native --release -- --manifest=test_data/real/_a0_runtime_manifest.json --only=<id>",
        "generated_at_epoch_ms": matrix_payload.get("generated_at_epoch_ms"),
        "vector_formula": matrix_payload.get("vector_formula", "x[i] = (i % 5) - 2"),
        "metrics_backend": matrix_payload.get("metrics_backend"),
        "microbenchmarks": matrix_payload.get("microbenchmarks"),
        "matrices": [],
    }
    entries = [m for m in payload.get("matrices", []) if m.get("id") != matrix_id]
    matrix_entry = matrix_payload["matrices"][0]
    matrix_entry["run_process_metadata"] = run_meta
    entries.append(matrix_entry)
    # preserve manifest order if possible
    payload["matrices"] = entries
    payload["updated_at_epoch_ms"] = matrix_payload.get("generated_at_epoch_ms")
    return payload


def merge_scipy_baseline(
    existing: dict[str, Any] | None,
    matrix_payload: dict[str, Any],
    matrix_id: str,
    run_meta: dict[str, Any],
) -> dict[str, Any]:
    payload = existing or {
        "schema_version": 1,
        "generated_at_utc": matrix_payload.get("generated_at_utc"),
        "engine": "SciPy",
        "environment": matrix_payload.get("environment"),
        "notes": matrix_payload.get("notes"),
        "matrices": [],
    }
    entries = [m for m in payload.get("matrices", []) if m.get("id") != matrix_id]
    matrix_entry = matrix_payload["matrices"][0]
    matrix_entry["run_process_metadata"] = run_meta
    entries.append(matrix_entry)
    payload["matrices"] = entries
    return payload


def sort_matrices(payload: dict[str, Any], order: list[str]) -> dict[str, Any]:
    rank = {mid: idx for idx, mid in enumerate(order)}
    payload["matrices"] = sorted(
        payload.get("matrices", []),
        key=lambda m: rank.get(m.get("id"), 10**6),
    )
    return payload


def normalize_native_matrices(payload: dict[str, Any]) -> None:
    for entry in payload.get("matrices", []):
        if "category" not in entry:
            entry["category"] = "unknown"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--native-output", type=Path, default=DEFAULT_NATIVE)
    parser.add_argument("--scipy-output", type=Path, default=DEFAULT_SCIPY)
    parser.add_argument("--wasm-output", type=Path, default=DEFAULT_WASM)
    parser.add_argument("--environment-output", type=Path, default=DEFAULT_ENV)
    parser.add_argument("--only", help="comma-separated matrix ids (subset)")
    parser.add_argument("--force", action="store_true", help="re-run matrices even if present in output JSON")
    parser.add_argument("--fetch", action="store_true", help="download missing real matrices via tools/fetch_real_matrices.py")
    parser.add_argument("--skip-native", action="store_true")
    parser.add_argument("--skip-scipy", action="store_true")
    parser.add_argument("--wasm", action="store_true", help="also run Wasm release profiling subset")
    parser.add_argument("--wasm-only", default="bcsstk03,gre_1107,laser,well1033,adder_dcop_03,fv1,bcsstk19")
    parser.add_argument("--no-report", action="store_true")
    parser.add_argument("--timeout", type=float, default=3600.0, help="per-matrix subprocess timeout seconds")
    args = parser.parse_args()

    real_manifest = load_manifest(args.manifest.resolve())
    runtime_manifest, all_entries = build_runtime_manifest(real_manifest, include_synthetic=True)
    order = [entry["id"] for entry in all_entries]
    selected = all_entries
    if args.only:
        wanted = [item.strip() for item in args.only.split(",") if item.strip()]
        known = {entry["id"] for entry in all_entries}
        unknown = [item for item in wanted if item not in known]
        if unknown:
            log(f"unknown matrix ids: {', '.join(unknown)}")
            return 2
        wanted_set = set(wanted)
        selected = [entry for entry in all_entries if entry["id"] in wanted_set]

    if args.fetch:
        missing = [entry for entry in real_manifest["matrices"] if not (REPO_ROOT / entry["local_file"]).exists()]
        if missing:
            cmd = [sys.executable, "tools/fetch_real_matrices.py", "--manifest", str(args.manifest)]
            res = subprocess.run(cmd, cwd=str(REPO_ROOT))
            if res.returncode != 0:
                log("fetch_real_matrices.py failed")
                return res.returncode
        else:
            log("all real matrices are already cached")

    env = collect_environment(real_manifest, all_entries)
    # Add tag metadata from manifest to environment for report.
    env["matrix_tags"] = {entry["id"]: entry.get("tags", []) for entry in all_entries}
    write_json_atomic(args.environment_output.resolve(), env)

    if not args.skip_native:
        existing = read_json_optional(args.native_output.resolve())
        existing_ids = {m.get("id") for m in (existing or {}).get("matrices", [])}
        for entry in selected:
            mid = entry["id"]
            if not args.force and mid in existing_ids:
                log(f"native {mid}: cached")
                continue
            if not (REPO_ROOT / entry["local_file"]).exists():
                raise RuntimeError(f"{mid}: missing {entry['local_file']}")
            log(f"native {mid}: profiling")
            argv = [
                "moon",
                "run",
                "harness/arch_a0_runner",
                "--target",
                "native",
                "--release",
                "--",
                f"--manifest={runtime_manifest.relative_to(REPO_ROOT).as_posix()}",
                f"--only={mid}",
            ]
            payload = run_runner_json(argv, timeout=args.timeout, label=f"native {mid}")
            meta = {"target": "native", "build": "release", "command": " ".join(argv)}
            existing = merge_native_baseline(existing, payload, mid, meta)
            existing = sort_matrices(existing, order)
            write_json_atomic(args.native_output.resolve(), existing)
            existing_ids.add(mid)

    if not args.skip_scipy:
        existing = read_json_optional(args.scipy_output.resolve())
        existing_ids = {m.get("id") for m in (existing or {}).get("matrices", [])}
        for entry in selected:
            mid = entry["id"]
            if not args.force and mid in existing_ids:
                log(f"scipy {mid}: cached")
                continue
            if not (REPO_ROOT / entry["local_file"]).exists():
                raise RuntimeError(f"{mid}: missing {entry['local_file']}")
            log(f"scipy {mid}: profiling")
            tmp_out = REPO_ROOT / "test_data" / "real" / f"_a0_scipy_{mid}.json"
            argv = [
                sys.executable,
                "tools/arch_a0_scipy.py",
                f"--manifest={runtime_manifest.relative_to(REPO_ROOT).as_posix()}",
                f"--only={mid}",
                f"--output={tmp_out}",
            ]
            started = time.time()
            res = run_capture(argv, timeout=args.timeout)
            if res.returncode != 0:
                raise RuntimeError(f"scipy {mid} failed: {res.stdout[-2000:]}\n{res.stderr[-3000:]}")
            payload = read_json_optional(tmp_out)
            if payload is None:
                raise RuntimeError(f"scipy {mid}: missing output JSON")
            try:
                tmp_out.unlink()
            except OSError:
                pass
            meta = {"target": "scipy", "command": " ".join(argv), "elapsed_s": round(time.time() - started, 2)}
            existing = merge_scipy_baseline(existing, payload, mid, meta)
            existing = sort_matrices(existing, order)
            write_json_atomic(args.scipy_output.resolve(), existing)
            existing_ids.add(mid)

    if args.wasm:
        wasm_ids = [item.strip() for item in args.wasm_only.split(",") if item.strip()]
        existing = read_json_optional(args.wasm_output.resolve())
        existing_ids = {m.get("id") for m in (existing or {}).get("matrices", [])}
        for entry in all_entries:
            mid = entry["id"]
            if mid not in wasm_ids:
                continue
            if not args.force and mid in existing_ids:
                log(f"wasm {mid}: cached")
                continue
            log(f"wasm {mid}: profiling")
            argv = [
                "moon",
                "run",
                "harness/arch_a0_runner",
                "--target",
                "wasm",
                "--release",
                "--",
                f"--manifest={runtime_manifest.relative_to(REPO_ROOT).as_posix()}",
                f"--only={mid}",
            ]
            try:
                payload = run_runner_json(argv, timeout=args.timeout, label=f"wasm {mid}")
            except Exception as exc:
                log(f"wasm {mid}: FAILED/BLOCKED: {exc}")
                existing = existing or {
                    "schema_version": 1,
                    "engine": "MoonBit",
                    "target": "wasm",
                    "build": "release",
                    "matrices": [],
                    "blocks": [],
                }
                existing.setdefault("blocks", []).append({"id": mid, "reason": str(exc)[:1000]})
                write_json_atomic(args.wasm_output.resolve(), existing)
                continue
            meta = {"target": "wasm", "build": "release", "command": " ".join(argv)}
            existing = merge_native_baseline(existing, payload, mid, meta)
            existing["target"] = "wasm"
            existing = sort_matrices(existing, order)
            write_json_atomic(args.wasm_output.resolve(), existing)
            existing_ids.add(mid)

    if not args.no_report:
        render = REPO_ROOT / "tools" / "render_arch_a0_report.py"
        if render.exists():
            log("rendering docs/ARCH_A0_BASELINE.md")
            res = run_capture([sys.executable, str(render)], timeout=120)
            if res.returncode != 0:
                log(f"report render failed:\n{res.stdout[-2000:]}\n{res.stderr[-3000:]}")
                return res.returncode
            log(res.stdout.strip())
        else:
            log("render_arch_a0_report.py not found; skipping report generation")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
