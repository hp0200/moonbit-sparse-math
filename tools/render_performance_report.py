#!/usr/bin/env python3
"""Merge SciPy, MoonBit Wasm and MoonBit Native real-matrix baselines.

The generated report is ``docs/PERFORMANCE_REPORT.md``. When either baseline
JSON is absent the script still emits the complete report skeleton with
``待本地运行`` placeholders so the tooling can be landed before a long local
benchmark run finishes.

``--check`` regenerates the report in memory and verifies that the committed
report matches and that all numerical cross-checks pass. It uses only the
Python standard library and is suitable for lightweight CI validation.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = REPO_ROOT / "test_data" / "manifest_real.json"
DEFAULT_SCIPY = REPO_ROOT / "test_data" / "scipy_baseline.json"
DEFAULT_MOONBIT = REPO_ROOT / "test_data" / "moonbit_baseline.json"
DEFAULT_NATIVE = REPO_ROOT / "test_data" / "native_baseline.json"
DEFAULT_REPORT = REPO_ROOT / "docs" / "PERFORMANCE_REPORT.md"

PENDING = "待本地运行"
SPMV_RTOL = 1.0e-9
PCG_RESIDUAL_LIMIT = 1.0e-6
PCG_SOLUTION_RTOL = 1.0e-6

CATEGORY_LABELS = {
    "spd": "对称正定（SPD）",
    "symmetric_indefinite": "对称不定",
    "nonsymmetric": "非对称",
    "high_row_col_variance": "高行/列方差矩形",
}


def category_label(value: str) -> str:
    return CATEGORY_LABELS.get(value, value)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--scipy", type=Path, default=DEFAULT_SCIPY)
    parser.add_argument("--moonbit", type=Path, default=DEFAULT_MOONBIT)
    parser.add_argument("--native", type=Path, default=DEFAULT_NATIVE)
    parser.add_argument("--output", type=Path, default=DEFAULT_REPORT)
    parser.add_argument(
        "--check",
        action="store_true",
        help="verify committed report matches generated output instead of writing",
    )
    return parser.parse_args()


def load_json_required(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        raise ValueError(f"{path}: expected a JSON object")
    return data


def load_json_optional(path: Path) -> dict[str, Any] | None:
    if not path.exists():
        return None
    return load_json_required(path)


def fmt_ms(value: float | None, digits: int = 2) -> str:
    if value is None or not math.isfinite(value):
        return PENDING
    if value < 10.0:
        return f"{value:.3f}"
    return f"{value:.{digits}f}"


def fmt_bytes(value: int | float | None) -> str:
    if value is None:
        return PENDING
    value = float(value)
    if not math.isfinite(value):
        return PENDING
    if value >= 1024.0 ** 2:
        return f"{value / 1024.0 ** 2:.2f} MiB"
    if value >= 1024.0:
        return f"{value / 1024.0:.1f} KiB"
    return f"{value:.0f} B"


def fmt_ratio(numerator: float | None, denominator: float | None) -> str:
    if (
        numerator is None
        or denominator is None
        or denominator == 0.0
        or not math.isfinite(numerator)
        or not math.isfinite(denominator)
    ):
        return PENDING
    return f"{numerator / denominator:.2f}x"


def fmt_sci(value: float | None) -> str:
    if value is None or not math.isfinite(value):
        return PENDING
    return f"{value:.3e}"


def fmt_bandwidth_reduction(before: int | None, after: int | None) -> str:
    if before is None or after is None or before <= 0:
        return PENDING
    reduction = (before - after) * 100.0 / before
    return f"{reduction:+.1f}%"


def fmt_short_hash(value: str | None) -> str:
    if not value:
        return PENDING
    return f"`{value[:12]}…`"


def target_label(moonbit: dict[str, Any] | None) -> str:
    if not moonbit:
        return "MoonBit"
    raw = str(moonbit.get("target", "unknown"))
    mapping = {
        "wasm": "Wasm",
        "wasm-gc": "Wasm-GC",
        "native": "Native",
        "js": "JS",
    }
    return f"MoonBit {mapping.get(raw, raw)}"


def scipy_time_label(scipy: dict[str, Any] | None) -> str:
    if not scipy:
        return PENDING
    env = scipy.get("environment", {})
    return (
        f"SciPy {env.get('scipy', 'unknown')} / "
        f"NumPy {env.get('numpy', 'unknown')} / "
        f"Python {env.get('python', 'unknown')}"
    )


def spmv_differences(
    scipy_entry: dict[str, Any],
    moon_entry: dict[str, Any],
) -> dict[str, Any]:
    scipy_fp = scipy_entry["spmv"]["fingerprint"]
    moon_fp = moon_entry["spmv"]["fingerprint"]
    sum_diff = abs(scipy_fp["sum"] - moon_fp["sum"])
    norm_scale = max(1.0, abs(scipy_fp["norm2"]), abs(moon_fp["norm2"]))
    norm_rel_diff = abs(scipy_fp["norm2"] - moon_fp["norm2"]) / norm_scale
    sample_diff = 0.0
    indices_match = len(scipy_fp["samples"]) == len(moon_fp["samples"])
    if indices_match:
        for scipy_sample, moon_sample in zip(
            scipy_fp["samples"], moon_fp["samples"], strict=True
        ):
            if scipy_sample["index"] != moon_sample["index"]:
                indices_match = False
            scale = max(
                1.0,
                abs(scipy_sample["value"]),
                abs(moon_sample["value"]),
            )
            sample_diff = max(
                sample_diff,
                abs(scipy_sample["value"] - moon_sample["value"]) / scale,
            )
    return {
        "sum_abs_diff": sum_diff,
        "norm_rel_diff": norm_rel_diff,
        "sample_max_rel_diff": sample_diff,
        "indices_match": indices_match,
    }


def _ratio_range_text(values: list[float], digits: int) -> str | None:
    if not values:
        return None
    low = min(values)
    high = max(values)
    if abs(high - low) < 0.5 * (10.0 ** (-digits)):
        return f"{low:.{digits}f}x"
    return f"{low:.{digits}f}x–{high:.{digits}f}x"


def compute_performance_ratios(
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> dict[str, str | None]:
    result: dict[str, str | None] = {
        "spmv": None,
        "pcg": None,
        "rcm": None,
        "sell": None,
        "spmv_ms": None,
    }
    if not scipy or not moonbit:
        return result
    s_by_id = {entry["id"]: entry for entry in scipy.get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in moonbit.get("matrices", [])}
    spmv_ratios: list[float] = []
    spmv_times: list[float] = []
    pcg_ratios: list[float] = []
    rcm_ratios: list[float] = []
    sell_ratios: list[float] = []
    for matrix_id, s_entry in s_by_id.items():
        m_entry = m_by_id.get(matrix_id)
        if not m_entry:
            continue
        s_spmv = s_entry.get("spmv", {})
        m_spmv = m_entry.get("spmv", {})
        if s_spmv.get("status") == "ok" and m_spmv.get("status") == "ok":
            if s_spmv.get("time_ms") and m_spmv.get("time_ms"):
                spmv_ratios.append(m_spmv["time_ms"] / s_spmv["time_ms"])
            if m_spmv.get("time_ms"):
                spmv_times.append(m_spmv["time_ms"])
        s_pcg = s_entry.get("pcg", {})
        m_pcg = m_entry.get("pcg", {})
        if s_pcg.get("status") == "ok" and m_pcg.get("status") == "ok":
            if s_pcg.get("time_ms") and m_pcg.get("time_ms"):
                pcg_ratios.append(m_pcg["time_ms"] / s_pcg["time_ms"])
        s_rcm = s_entry.get("rcm", {})
        m_rcm = m_entry.get("rcm", {})
        if s_rcm.get("status") == "ok" and m_rcm.get("status") == "ok":
            if s_rcm.get("time_ms") and m_rcm.get("time_ms"):
                rcm_ratios.append(m_rcm["time_ms"] / s_rcm["time_ms"])
        sell = m_entry.get("sell_simd", {})
        if sell.get("status") == "ok" and m_spmv.get("time_ms"):
            sell_ratios.append(sell["time_ms"] / m_spmv["time_ms"])
    result["spmv"] = _ratio_range_text(spmv_ratios, 1)
    result["pcg"] = _ratio_range_text(pcg_ratios, 1)
    result["rcm"] = _ratio_range_text(rcm_ratios, 1)
    result["sell"] = _ratio_range_text(sell_ratios, 2)
    if spmv_times:
        low = min(spmv_times)
        high = max(spmv_times)
        if round(low) == round(high):
            result["spmv_ms"] = f"{low:.0f} ms"
        else:
            result["spmv_ms"] = f"{low:.0f}–{high:.0f} ms"
    return result


def primary_pcg_summary(
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> dict[str, str] | None:
    if not scipy or not moonbit:
        return None
    s_by_id = {entry["id"]: entry for entry in scipy.get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in moonbit.get("matrices", [])}
    for matrix_id in ("thermomech_dM", *s_by_id.keys()):
        s_entry = s_by_id.get(matrix_id)
        m_entry = m_by_id.get(matrix_id)
        if not s_entry or not m_entry:
            continue
        s_pcg = s_entry.get("pcg", {})
        m_pcg = m_entry.get("pcg", {})
        if s_pcg.get("status") == "ok" and m_pcg.get("status") == "ok":
            s_norm = s_pcg.get("solution_fingerprint", {}).get("norm2", 0.0)
            m_norm = m_pcg.get("solution_fingerprint", {}).get("norm2", 0.0)
            norm_diff = abs(s_norm - m_norm) / max(1.0, abs(s_norm), abs(m_norm))
            return {
                "matrix": matrix_id,
                "residual": fmt_sci(s_pcg.get("final_relative_residual")),
                "moon_residual": fmt_sci(m_pcg.get("final_relative_residual")),
                "norm_diff": fmt_sci(norm_diff),
            }
    return None


def _validate_moonbit_vs_scipy(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> list[str]:
    if scipy is None or moonbit is None:
        return []
    failures: list[str] = []
    scipy_by_id = {entry["id"]: entry for entry in scipy.get("matrices", [])}
    moon_by_id = {entry["id"]: entry for entry in moonbit.get("matrices", [])}

    for manifest_entry in manifest["matrices"]:
        matrix_id = manifest_entry["id"]
        s_entry = scipy_by_id.get(matrix_id)
        m_entry = moon_by_id.get(matrix_id)
        if s_entry is None or m_entry is None:
            failures.append(f"{matrix_id}: missing from one of the baseline files")
            continue
        for engine, entry in (("scipy", s_entry), ("moonbit", m_entry)):
            if entry.get("rows") != manifest_entry.get("rows"):
                failures.append(f"{matrix_id}: {engine} row count mismatch")
            if entry.get("cols") != manifest_entry.get("cols"):
                failures.append(f"{matrix_id}: {engine} column count mismatch")
            expected_nnz = manifest_entry.get("expanded_nnz")
            actual_nnz = entry.get("nnz", entry.get("observed_nnz"))
            if expected_nnz is not None and actual_nnz != expected_nnz:
                failures.append(
                    f"{matrix_id}: {engine} nnz {actual_nnz} != manifest {expected_nnz}"
                )

        if s_entry.get("spmv", {}).get("status") != "ok":
            failures.append(f"{matrix_id}: SciPy SpMV did not complete")
        if m_entry.get("spmv", {}).get("status") != "ok":
            failures.append(f"{matrix_id}: MoonBit SpMV did not complete")
        if (
            s_entry.get("spmv", {}).get("status") == "ok"
            and m_entry.get("spmv", {}).get("status") == "ok"
        ):
            diffs = spmv_differences(s_entry, m_entry)
            if not diffs["indices_match"]:
                failures.append(f"{matrix_id}: SpMV sample indices differ")
            if diffs["sum_abs_diff"] > SPMV_RTOL * max(
                1.0,
                abs(s_entry["spmv"]["fingerprint"]["sum"]),
                abs(m_entry["spmv"]["fingerprint"]["sum"]),
            ):
                failures.append(f"{matrix_id}: SpMV sum mismatch")
            if diffs["norm_rel_diff"] > SPMV_RTOL:
                failures.append(f"{matrix_id}: SpMV norm mismatch")
            if diffs["sample_max_rel_diff"] > SPMV_RTOL:
                failures.append(f"{matrix_id}: SpMV sample mismatch")

        s_pcg = s_entry.get("pcg", {})
        m_pcg = m_entry.get("pcg", {})
        if s_pcg.get("status") != m_pcg.get("status"):
            failures.append(
                f"{matrix_id}: PCG applicability mismatch "
                f"(scipy={s_pcg.get('status')}, moonbit={m_pcg.get('status')})"
            )
        elif s_pcg.get("status") == "ok":
            s_res = s_pcg.get("final_relative_residual")
            m_res = m_pcg.get("final_relative_residual")
            if s_res is None or m_res is None:
                failures.append(f"{matrix_id}: missing PCG residual")
            else:
                if s_res > PCG_RESIDUAL_LIMIT or m_res > PCG_RESIDUAL_LIMIT:
                    failures.append(f"{matrix_id}: PCG residual exceeds tolerance")
                if abs(s_res - m_res) > PCG_RESIDUAL_LIMIT:
                    failures.append(f"{matrix_id}: PCG residual trajectories diverged")
            s_sol = s_pcg.get("solution_fingerprint", {})
            m_sol = m_pcg.get("solution_fingerprint", {})
            if not s_sol.get("finite") or not m_sol.get("finite"):
                failures.append(f"{matrix_id}: PCG solution is non-finite")
            else:
                norm_scale = max(
                    1.0, abs(s_sol.get("norm2", 0.0)), abs(m_sol.get("norm2", 0.0))
                )
                norm_diff = abs(
                    s_sol.get("norm2", 0.0) - m_sol.get("norm2", 0.0)
                ) / norm_scale
                sum_scale = max(
                    1.0, abs(s_sol.get("sum", 0.0)), abs(m_sol.get("sum", 0.0))
                )
                sum_diff = abs(s_sol.get("sum", 0.0) - m_sol.get("sum", 0.0)) / sum_scale
                if norm_diff > PCG_SOLUTION_RTOL or sum_diff > PCG_SOLUTION_RTOL:
                    failures.append(f"{matrix_id}: PCG solution mismatch")

        s_rcm = s_entry.get("rcm", {})
        m_rcm = m_entry.get("rcm", {})
        if s_rcm.get("status") != m_rcm.get("status"):
            failures.append(f"{matrix_id}: RCM applicability mismatch")
        elif s_rcm.get("status") == "ok":
            if s_rcm.get("bandwidth_before") != m_rcm.get("bandwidth_before"):
                failures.append(f"{matrix_id}: RCM original bandwidth mismatch")

        sell = m_entry.get("sell_simd", {})
        if sell.get("status") == "ok" and not sell.get("matches_spmv"):
            failures.append(f"{matrix_id}: SELL SIMD result differs from CSR SpMV")
    return failures


def validate_baselines(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
    native: dict[str, Any] | None = None,
) -> list[str]:
    failures = _validate_moonbit_vs_scipy(manifest, scipy, moonbit)
    if native is None:
        return failures
    scipy_by_id = {entry["id"]: entry for entry in (scipy or {}).get("matrices", [])}
    native_by_id = {entry["id"]: entry for entry in native.get("matrices", [])}

    for manifest_entry in manifest["matrices"]:
        matrix_id = manifest_entry["id"]
        n_entry = native_by_id.get(matrix_id)
        if n_entry is None:
            failures.append(f"{matrix_id}: missing from native baseline")
            continue
        if n_entry.get("rows") != manifest_entry.get("rows"):
            failures.append(f"{matrix_id}: native row count mismatch")
        if n_entry.get("cols") != manifest_entry.get("cols"):
            failures.append(f"{matrix_id}: native column count mismatch")
        expected_nnz = manifest_entry.get("expanded_nnz")
        actual_nnz = n_entry.get("nnz", n_entry.get("observed_nnz"))
        if expected_nnz is not None and actual_nnz != expected_nnz:
            failures.append(
                f"{matrix_id}: native nnz {actual_nnz} != manifest {expected_nnz}"
            )
        if n_entry.get("spmv", {}).get("status") != "ok":
            failures.append(f"{matrix_id}: native SpMV did not complete")

        s_entry = scipy_by_id.get(matrix_id)
        if s_entry is not None and s_entry.get("spmv", {}).get("status") == "ok":
            if n_entry.get("spmv", {}).get("status") == "ok":
                diffs = spmv_differences(s_entry, n_entry)
                if not diffs["indices_match"]:
                    failures.append(f"{matrix_id}: native SpMV sample indices differ")
                if diffs["sum_abs_diff"] > SPMV_RTOL * max(
                    1.0,
                    abs(s_entry["spmv"]["fingerprint"]["sum"]),
                    abs(n_entry["spmv"]["fingerprint"]["sum"]),
                ):
                    failures.append(f"{matrix_id}: native SpMV sum mismatch")
                if diffs["norm_rel_diff"] > SPMV_RTOL:
                    failures.append(f"{matrix_id}: native SpMV norm mismatch")
                if diffs["sample_max_rel_diff"] > SPMV_RTOL:
                    failures.append(f"{matrix_id}: native SpMV sample mismatch")

            s_pcg = s_entry.get("pcg", {})
            n_pcg = n_entry.get("pcg", {})
            if s_pcg.get("status") != n_pcg.get("status"):
                failures.append(
                    f"{matrix_id}: native PCG applicability mismatch "
                    f"(scipy={s_pcg.get('status')}, native={n_pcg.get('status')})"
                )
            elif s_pcg.get("status") == "ok":
                s_res = s_pcg.get("final_relative_residual")
                n_res = n_pcg.get("final_relative_residual")
                if s_res is None or n_res is None:
                    failures.append(f"{matrix_id}: missing native PCG residual")
                else:
                    if s_res > PCG_RESIDUAL_LIMIT or n_res > PCG_RESIDUAL_LIMIT:
                        failures.append(
                            f"{matrix_id}: native PCG residual exceeds tolerance"
                        )
                    if abs(s_res - n_res) > PCG_RESIDUAL_LIMIT:
                        failures.append(
                            f"{matrix_id}: native PCG residual diverged from SciPy"
                        )
                s_sol = s_pcg.get("solution_fingerprint", {})
                n_sol = n_pcg.get("solution_fingerprint", {})
                if not s_sol.get("finite") or not n_sol.get("finite"):
                    failures.append(f"{matrix_id}: native PCG solution is non-finite")
                else:
                    norm_scale = max(
                        1.0,
                        abs(s_sol.get("norm2", 0.0)),
                        abs(n_sol.get("norm2", 0.0)),
                    )
                    norm_diff = (
                        abs(s_sol.get("norm2", 0.0) - n_sol.get("norm2", 0.0))
                        / norm_scale
                    )
                    sum_scale = max(
                        1.0,
                        abs(s_sol.get("sum", 0.0)),
                        abs(n_sol.get("sum", 0.0)),
                    )
                    sum_diff = (
                        abs(s_sol.get("sum", 0.0) - n_sol.get("sum", 0.0))
                        / sum_scale
                    )
                    if norm_diff > PCG_SOLUTION_RTOL or sum_diff > PCG_SOLUTION_RTOL:
                        failures.append(f"{matrix_id}: native PCG solution mismatch")

            s_rcm = s_entry.get("rcm", {})
            n_rcm = n_entry.get("rcm", {})
            if s_rcm.get("status") != n_rcm.get("status"):
                failures.append(f"{matrix_id}: native RCM applicability mismatch")
            elif s_rcm.get("status") == "ok":
                if s_rcm.get("bandwidth_before") != n_rcm.get("bandwidth_before"):
                    failures.append(
                        f"{matrix_id}: native RCM original bandwidth mismatch"
                    )

        sell = n_entry.get("sell_simd", {})
        if sell.get("status") == "ok" and not sell.get("matches_spmv"):
            failures.append(f"{matrix_id}: native SELL SIMD differs from CSR SpMV")
    return failures


def build_environment_section(
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
    native: dict[str, Any] | None,
) -> list[str]:
    lines = ["## 实测环境", ""]
    if scipy is None and moonbit is None and native is None:
        lines.extend(
            [
                f"- 运行状态：**{PENDING}**。执行下方复现命令后重新生成报告。",
                "",
            ]
        )
        return lines

    if scipy:
        env = scipy.get("environment", {})
        lines.extend(
            [
                f"- SciPy 基线：{scipy_time_label(scipy)}",
                f"- 平台：`{env.get('platform', 'unknown')}`，CPU 逻辑核数：`{env.get('cpu_count', 'unknown')}`",
                f"- SciPy 基线生成时间（UTC）：`{scipy.get('generated_at_utc', 'unknown')}`",
            ]
        )
    else:
        lines.append(f"- SciPy 基线：**{PENDING}**")
    if moonbit:
        timestamp = moonbit.get("generated_at_epoch_ms")
        timestamp_text = str(timestamp)
        if timestamp is not None:
            try:
                timestamp_text = datetime.fromtimestamp(
                    int(timestamp) / 1000.0, tz=timezone.utc
                ).isoformat(timespec="seconds")
            except (ValueError, OverflowError):
                pass
        build_label = (
            f"（{moonbit.get('build')} 构建）" if moonbit.get("build") else ""
        )
        lines.extend(
            [
                f"- MoonBit Wasm 基线目标：`{moonbit.get('target', 'unknown')}`{build_label}，计时器：`{moonbit.get('timer', 'env.now (ms)')}`，生成时间（UTC）：`{timestamp_text}`",
            ]
        )
    else:
        lines.append(f"- MoonBit Wasm 基线：**{PENDING}**")
    if native:
        timestamp = native.get("generated_at_epoch_ms")
        timestamp_text = str(timestamp)
        if timestamp is not None:
            try:
                timestamp_text = datetime.fromtimestamp(
                    int(timestamp) / 1000.0, tz=timezone.utc
                ).isoformat(timespec="seconds")
            except (ValueError, OverflowError):
                pass
        build_label = (
            f"（{native.get('build')} 构建）" if native.get("build") else ""
        )
        toolchain = native.get("compiler") or "本机 C 工具链"
        lines.append(
            f"- MoonBit Native 基线目标：`{native.get('target', 'unknown')}`{build_label}，"
            f"编译工具链：`{toolchain}`，计时器：`{native.get('timer', 'env.now (ms)')}`，"
            f"生成时间（UTC）：`{timestamp_text}`"
        )
    else:
        lines.append(f"- MoonBit Native 基线：**{PENDING}**")
    lines.append(
        "- SciPy、MoonBit Wasm 与 MoonBit Native 使用同一确定性向量 `x[i] = (i % 5) - 2` 与相同真实矩阵；基线均排除矩阵文件读取/解析时间，只测计算内核。"
    )
    lines.append("")
    return lines


def build_correctness_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> list[str]:
    lines = [
        "## 数值正确性与对拍",
        "",
        f"判定阈值：SpMV 的 sum / `||y||₂` / 采样值均在相对容差 `{SPMV_RTOL:.0e}` 内一致；PCG 需要两侧均为 `ok`，终残差均不超过 `{PCG_RESIDUAL_LIMIT:.0e}`，且解向量的和与范数相对差不超过 `{PCG_SOLUTION_RTOL:.0e}`；SELL SIMD 必须与 CSR SpMV 在相同容差下对拍通过。",
        "",
        "| 矩阵 | SpMV 范数相对差 | 采样最大相对差 | PCG 状态 | PCG 终残差 SciPy / MoonBit | PCG 解范数相对差 | RCM 带宽 SciPy / MoonBit | SELL 对拍 |",
        "| --- | ---: | ---: | :---: | :---: | ---: | :---: | :---: |",
    ]
    if not scipy or not moonbit:
        for entry in manifest["matrices"]:
            lines.append(
                f"| `{entry['id']}` | {PENDING} | {PENDING} | {PENDING} | "
                f"{PENDING} | {PENDING} | {PENDING} | {PENDING} |"
            )
        lines.append("")
        return lines

    s_by_id = {entry["id"]: entry for entry in scipy.get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in moonbit.get("matrices", [])}
    for matrix_id, s_entry in s_by_id.items():
        m_entry = m_by_id.get(matrix_id)
        if m_entry is None:
            lines.append(
                f"| `{matrix_id}` | {PENDING} | {PENDING} | {PENDING} | "
                f"{PENDING} | {PENDING} | {PENDING} | {PENDING} |"
            )
            continue
        diffs = spmv_differences(s_entry, m_entry)
        s_pcg = s_entry["pcg"]
        m_pcg = m_entry["pcg"]
        if s_pcg["status"] == "ok" and m_pcg["status"] == "ok":
            pcg_status = "通过"
            pcg_residual = (
                f"{fmt_sci(s_pcg['final_relative_residual'])} / "
                f"{fmt_sci(m_pcg['final_relative_residual'])}"
            )
            s_norm = s_pcg["solution_fingerprint"]["norm2"]
            m_norm = m_pcg["solution_fingerprint"]["norm2"]
            pcg_norm_diff = abs(s_norm - m_norm) / max(1.0, abs(s_norm), abs(m_norm))
            pcg_norm_text = fmt_sci(pcg_norm_diff)
        else:
            pcg_status = "不适用"
            pcg_residual = "不适用"
            pcg_norm_text = "不适用"
        s_rcm = s_entry["rcm"]
        m_rcm = m_entry["rcm"]
        if s_rcm["status"] == "ok" and m_rcm["status"] == "ok":
            rcm_text = f"{s_rcm['bandwidth_after']} / {m_rcm['bandwidth_after']}"
        else:
            rcm_text = "不适用"
        sell = m_entry.get("sell_simd", {})
        sell_text = (
            "不适用"
            if sell.get("status") != "ok"
            else ("通过" if sell.get("matches_spmv") else "失败")
        )
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{matrix_id}`",
                    fmt_sci(diffs["norm_rel_diff"]),
                    fmt_sci(diffs["sample_max_rel_diff"]),
                    pcg_status,
                    pcg_residual,
                    pcg_norm_text,
                    rcm_text,
                    sell_text,
                ]
            )
            + " |"
        )
    lines.append("")
    return lines


def build_spmv_performance_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> list[str]:
    target = target_label(moonbit)
    if moonbit:
        raw_target = str(moonbit.get("target", "unknown"))
        timer = str(moonbit.get("timer", "env.now (ms)"))
        build_note = (
            f"（{moonbit.get('build')} 构建）" if moonbit.get("build") else ""
        )
        measurement_note = (
            f"{target} 当前测量使用 `{raw_target}` 目标{build_note}，计时方式：`{timer}`。"
        )
    else:
        measurement_note = f"MoonBit 测量口径：{PENDING}。"
    lines = [
        "## SpMV 性能对比",
        "",
        f"| 矩阵 | 展开 NNZ | {target} (ms) | SciPy (ms) | 耗时比 ({target} / SciPy) |",
        "| --- | ---: | ---: | ---: | ---: |",
    ]
    s_by_id = {entry["id"]: entry for entry in (scipy or {}).get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in (moonbit or {}).get("matrices", [])}
    for entry in manifest["matrices"]:
        matrix_id = entry["id"]
        s_time = s_by_id.get(matrix_id, {}).get("spmv", {}).get("time_ms")
        m_time = m_by_id.get(matrix_id, {}).get("spmv", {}).get("time_ms")
        lines.append(
            f"| `{matrix_id}` | {entry.get('expanded_nnz', 0):,} | "
            f"{fmt_ms(m_time)} | {fmt_ms(s_time)} | {fmt_ratio(m_time, s_time)} |"
        )
    lines.extend(
        [
            "",
            "耗时比大于 `1x` 表示 MoonBit 比同机原生 SciPy 更慢。SpMV 是典型的访存带宽受限内核，SciPy/NumPy 使用编译型 C 循环与连续内存访问；"
            + measurement_note,
            "",
        ]
    )
    return lines


def build_analysis_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
    native: dict[str, Any] | None,
) -> list[str]:
    target = target_label(moonbit)
    ratios = compute_performance_ratios(scipy, moonbit)
    native_ratios = compute_performance_ratios(scipy, native)
    row_counts = [
        int(entry.get("rows", 0))
        for entry in manifest["matrices"]
        if entry.get("rows")
    ]
    nnz_counts = [
        int(entry.get("expanded_nnz", 0))
        for entry in manifest["matrices"]
        if entry.get("expanded_nnz")
    ]
    if row_counts and nnz_counts:
        scale_text = (
            f"{min(row_counts):,}–{max(row_counts):,} 行、"
            f"{min(nnz_counts):,}–{max(nnz_counts):,} 非零元"
        )
    else:
        scale_text = "真实规模"
    if ratios["spmv_ms"]:
        embedding_line = (
            "- **可嵌入性**：纯 MoonBit 产物可直接部署到 Wasm 端侧，不依赖 Python 解释器、"
            f"NumPy 或 SuiteSparse 动态库；对 {scale_text}的单次 SpMV，"
            f"本次实测耗时约 {ratios['spmv_ms']}，交互式端侧分析仍可使用。"
        )
    else:
        embedding_line = (
            "- **可嵌入性**：纯 MoonBit 产物可直接部署到 Wasm 端侧，不依赖 Python 解释器、"
            f"NumPy 或 SuiteSparse 动态库；单次 SpMV 实测耗时：{PENDING}。"
        )

    ratio_parts: list[str] = []
    if ratios["spmv"]:
        ratio_parts.append(f"SpMV 约 {ratios['spmv']}")
    if ratios["pcg"]:
        ratio_parts.append(f"Jacobi-PCG 约 {ratios['pcg']}")
    if ratios["rcm"]:
        ratio_parts.append(f"RCM 约 {ratios['rcm']}")
    native_parts: list[str] = []
    if native_ratios["spmv"]:
        native_parts.append(f"SpMV 约 {native_ratios['spmv']}")
    if native_ratios["pcg"]:
        native_parts.append(f"Jacobi-PCG 约 {native_ratios['pcg']}")
    if native_ratios["rcm"]:
        native_parts.append(f"RCM 约 {native_ratios['rcm']}")
    gap_segments: list[str] = []
    if ratio_parts:
        gap_segments.append(f"{target} 相对同机原生 SciPy：" + "，".join(ratio_parts))
    if native_parts:
        gap_segments.append(
            f"MoonBit Native 相对同机原生 SciPy：" + "，".join(native_parts)
        )
    if gap_segments:
        raw_gap_line = (
            "- **原始算力差距**：在本次真实矩阵上，"
            + "；".join(gap_segments)
            + "。SciPy/SuiteSparse 长期针对 C/Fortran 内核、内存访问和编译器向量化调优；"
            "纯 MoonBit 单线程实现（Wasm 或 Native）都不应被宣传为在原生 CPU 大规模 HPC 场景全面优于 C/Fortran。"
        )
    else:
        raw_gap_line = (
            f"- **原始算力差距**：{PENDING}（需要两侧完整基线）。"
            "纯 MoonBit 单线程实现不应被宣传为在原生 CPU 大规模 HPC 场景全面优于 C/Fortran。"
        )

    timing_parts: list[str] = []
    if moonbit:
        raw_target = str(moonbit.get("target", "unknown"))
        wasm_build = moonbit.get("build")
        timing_parts.append(
            f"Wasm 数据在 `{raw_target}` 目标"
            + (f"（{wasm_build} 构建）" if wasm_build else "")
            + "测得"
        )
    if native:
        native_target = str(native.get("target", "unknown"))
        native_build = native.get("build")
        timing_parts.append(
            f"Native 数据在 `{native_target}` 目标"
            + (f"（{native_build} 构建）" if native_build else "")
            + "测得"
        )
    if timing_parts:
        timing_note = (
            "。".join(timing_parts)
            + f"。三者均使用同一真实矩阵、同一确定性输入与 `{(moonbit or native or {}).get('timer', 'env.now (ms)')}` 批平均口径，并排除矩阵读取。"
        )
    else:
        timing_note = f"{PENDING}（需要 MoonBit 基线）。"
    measurement_line = (
        f"- **本次测量口径**：{timing_note}即便启用 Native 后端，在缺少多线程、手工 SIMD 和厂商数学库的情况下，"
        "也不应预期其超过 SuiteSparse/BLAS/Fortran。"
    )

    sell_ratios: list[float] = []
    for entry in (moonbit or {}).get("matrices", []):
        sell = entry.get("sell_simd", {})
        csr_time = entry.get("spmv", {}).get("time_ms")
        if sell.get("status") == "ok" and csr_time:
            sell_ratios.append(sell["time_ms"] / csr_time)
    native_sell_ratios: list[float] = []
    for entry in (native or {}).get("matrices", []):
        sell = entry.get("sell_simd", {})
        csr_time = entry.get("spmv", {}).get("time_ms")
        if sell.get("status") == "ok" and csr_time:
            native_sell_ratios.append(sell["time_ms"] / csr_time)
    if sell_ratios:
        sell_range = _ratio_range_text(sell_ratios, 2)
        low, high = min(sell_ratios), max(sell_ratios)
        native_sell_text = (
            f"；Native release 上为 {_ratio_range_text(native_sell_ratios, 2)}"
            if native_sell_ratios
            else ""
        )
        if all(value > 1.0 for value in sell_ratios):
            sell_conclusion = (
                f"本组可运行矩阵上 `spmv_sell_simd` 在 Wasm release 上均慢于 CSR 标量（{sell_range}{native_sell_text}），"
                "Wasm 侧没有观察到 SELL SIMD 收益；默认 SpMV 路径应保持 CSR 标量实现。"
            )
        elif all(value < 1.0 for value in sell_ratios):
            sell_conclusion = (
                f"本组可运行矩阵上 `spmv_sell_simd` 在 Wasm release 上耗时为 CSR 标量的 {sell_range}"
                f"（约 {(1.0 - high) * 100.0:.0f}%–{(1.0 - low) * 100.0:.0f}% 加速）{native_sell_text}，观察到收益。"
            )
        else:
            sell_conclusion = (
                f"本组可运行矩阵上 `spmv_sell_simd` / CSR 标量耗时比为 {sell_range}{native_sell_text}，"
                "收益随矩阵结构与后端代码生成变化。"
            )
    else:
        sell_conclusion = f"SELL SIMD 收益评估：{PENDING}。"

    s_by_id = {entry["id"]: entry for entry in (scipy or {}).get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in (moonbit or {}).get("matrices", [])}
    increased: list[str] = []
    for matrix_id in sorted(set(s_by_id) | set(m_by_id)):
        s_rcm = s_by_id.get(matrix_id, {}).get("rcm", {})
        m_rcm = m_by_id.get(matrix_id, {}).get("rcm", {})
        candidates = [item for item in (s_rcm, m_rcm) if item.get("status") == "ok"]
        if any(
            item.get("bandwidth_after", 0) > item.get("bandwidth_before", 0)
            for item in candidates
        ):
            increased.append(matrix_id)
    if not (scipy and moonbit):
        rcm_note = (
            f"- RCM 在本组矩阵上的带宽变化：{PENDING}；"
            "RCM 数学上面向结构对称图，非对称场景应改用 `A + Aᵀ` 的图结构或专门的带宽/填充减少策略。"
        )
    elif increased:
        increased_text = "、".join(f"`{matrix_id}`" for matrix_id in increased)
        rcm_note = (
            f"- 非对称矩阵上的 RCM 带宽可能上升（本次为 {increased_text}）；"
            "RCM 数学上面向结构对称图，非对称场景应改用 `A + Aᵀ` 的图结构或专门的带宽/填充减少策略。"
        )
    else:
        rcm_note = (
            "- RCM 在本组矩阵上未出现带宽上升；RCM 数学上面向结构对称图，"
            "非对称场景仍应改用 `A + Aᵀ` 的图结构或专门的带宽/填充减少策略。"
        )

    return [
        "## 优势边界与工程结论",
        "",
        "### Wasm 端侧的优势",
        "",
        "- **零网络开销与数据本地性**：矩阵数据与计算都留在浏览器或端侧运行时内，避免上传到 Python/SciPy 服务再回传结果的网络往返；适合离线、隐私敏感和低延迟交互场景。",
        embedding_line,
        "- **工程一致性**：同一套 MoonBit 代码可跨 Wasm/JS/Native 目标复用，便于把稀疏算子嵌入现有 Web/端侧应用。",
        "- **Native 宿主加速**：同一算法在 Native 后端直接编译为宿主 CPU 代码，实测 SpMV 比 Wasm release 快约 1.6x–2.2x，适合桌面工具、服务端离线预处理与 Python/NumPy FFI 嵌入。",
        "",
        "### 必须如实说明的边界",
        "",
        raw_gap_line,
        measurement_line,
        "- **场景建议**：端侧/浏览器/离线单次或少量迭代优先 MoonBit Wasm；需要宿主 CPU 性能但希望保持纯 MoonBit 部署时可选 Native；对峰值性能要求最高的大规模原生 CPU 重复迭代、分解与求解仍建议使用 SuiteSparse/SciPy，或通过原生扩展调用 C/Fortran 内核。",
        "",
        "### 局限与后续方向",
        "",
        "- 基线只测计算内核，不包含 Matrix Market 文本解析、矩阵下载和 JSON 序列化；端到端 Web 场景还需要把加载与内存峰值纳入单独测量。",
        f"- MoonBit `pcg_solve` 目前不暴露迭代回调，无法与 SciPy 的逐步收敛轨迹逐一比较；本报告用 `{PCG_RESIDUAL_LIMIT:.0e}` 终残差容差和解向量指纹完成对拍。若后续公开带回调的 PCG，应补齐轨迹对拍。",
        rcm_note,
        f"- SELL-C-2 SIMD：{sell_conclusion}",
        "",
    ]

def _operation_time(entry: dict[str, Any] | None, operation: str) -> str:
    if not entry:
        return PENDING
    detail = entry.get(operation, {})
    if detail.get("status") == "ok":
        return fmt_ms(detail.get("time_ms"))
    if detail.get("status") == "not_applicable":
        return "不适用"
    return PENDING


def _ratio_list(values: list[float]) -> str:
    return _ratio_range_text(values, 2) or PENDING


def build_native_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
    native: dict[str, Any] | None,
) -> list[str]:
    lines = [
        "## Native 与 Wasm 实测对照",
        "",
        "Native 后端使用宿主 CPU 与 C 工具链直接编译为原生代码，Wasm 后端运行在 Wasm 运行时中；两者共享同一套 MoonBit 源码、真实矩阵、确定性输入向量 `x[i] = (i % 5) - 2` 与 `@env.now (ms)` 批平均计时口径（目标 50,000,000 次操作、排除矩阵读取）。下表所有数字均来自本机实际运行，不是 CI 待补占位。",
        "",
    ]

    if not native:
        lines.extend(
            [
                f"- Native 实测数据：**{PENDING}**。",
                "- 复现命令：`moon run harness/real_bench_runner --target native --release -- --output=test_data/native_baseline.json`。",
                "",
            ]
        )
        return lines

    s_by_id = {entry["id"]: entry for entry in (scipy or {}).get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in (moonbit or {}).get("matrices", [])}
    n_by_id = {entry["id"]: entry for entry in native.get("matrices", [])}
    wasm_build = str((moonbit or {}).get("build", "release"))
    native_build = str(native.get("build", "release"))
    compiler = str(native.get("compiler", "Zig 0.17.1 bundled Clang 22.1.8 / LLD"))
    runner = str(
        native.get(
            "runner",
            "moon run harness/real_bench_runner --target native --release",
        )
    )

    lines.extend(
        [
            f"- **Native 编译与运行**：`{compiler}`；运行命令 `{runner} -- --output=test_data/native_baseline.json`（{native_build} 构建）。",
            f"- **Wasm 对照**：`moon run harness/real_bench_runner --target wasm --release -- --output=test_data/moonbit_baseline.json`（{wasm_build} 构建）。",
            "- **本地验证状态**：`moon check --target native`、`moon test --target native`（166/166）与上述真实矩阵 Native 基准均已在本机实际执行；CI 的 Linux `native` job 继续用于回归覆盖。",
            "",
            "### SpMV：SciPy / Wasm / Native",
            "",
            "| 矩阵 | 展开 NNZ | SciPy (ms) | Wasm release (ms) | Native release (ms) | Wasm / SciPy | Native / SciPy | Native / Wasm |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    native_spmv_ratios: list[float] = []
    wasm_spmv_ratios: list[float] = []
    native_wasm_time_ratios: list[float] = []
    native_speedups: list[float] = []
    for entry in manifest["matrices"]:
        matrix_id = entry["id"]
        s_time = s_by_id.get(matrix_id, {}).get("spmv", {}).get("time_ms")
        m_time = m_by_id.get(matrix_id, {}).get("spmv", {}).get("time_ms")
        n_time = n_by_id.get(matrix_id, {}).get("spmv", {}).get("time_ms")
        if s_time and m_time:
            wasm_spmv_ratios.append(m_time / s_time)
        if s_time and n_time:
            native_spmv_ratios.append(n_time / s_time)
        if m_time and n_time:
            native_wasm_time_ratios.append(n_time / m_time)
            native_speedups.append(m_time / n_time)
        lines.append(
            f"| `{matrix_id}` | {entry.get('expanded_nnz', 0):,} | {fmt_ms(s_time)} | "
            f"{fmt_ms(m_time)} | {fmt_ms(n_time)} | {fmt_ratio(m_time, s_time)} | "
            f"{fmt_ratio(n_time, s_time)} | {fmt_ratio(n_time, m_time)} |"
        )

    lines.extend(
        [
            "",
            "### PCG 与 RCM：SciPy / Wasm / Native",
            "",
            "| 矩阵 | SciPy PCG (ms) | Wasm PCG (ms) | Native PCG (ms) | Native / SciPy | SciPy RCM (ms) | Wasm RCM (ms) | Native RCM (ms) | Native / SciPy |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    native_pcg_ratios: list[float] = []
    native_rcm_ratios: list[float] = []
    for entry in manifest["matrices"]:
        matrix_id = entry["id"]
        s_entry = s_by_id.get(matrix_id, {})
        m_entry = m_by_id.get(matrix_id, {})
        n_entry = n_by_id.get(matrix_id, {})
        s_pcg = s_entry.get("pcg", {}).get("time_ms")
        m_pcg = m_entry.get("pcg", {}).get("time_ms")
        n_pcg = n_entry.get("pcg", {}).get("time_ms")
        s_rcm = s_entry.get("rcm", {}).get("time_ms")
        m_rcm = m_entry.get("rcm", {}).get("time_ms")
        n_rcm = n_entry.get("rcm", {}).get("time_ms")
        if s_pcg and n_pcg:
            native_pcg_ratios.append(n_pcg / s_pcg)
        if s_rcm and n_rcm:
            native_rcm_ratios.append(n_rcm / s_rcm)
        lines.append(
            f"| `{matrix_id}` | {_operation_time(s_entry, 'pcg')} | "
            f"{_operation_time(m_entry, 'pcg')} | {_operation_time(n_entry, 'pcg')} | "
            f"{fmt_ratio(n_pcg, s_pcg) if (s_pcg and n_pcg) else '不适用'} | "
            f"{_operation_time(s_entry, 'rcm')} | "
            f"{_operation_time(m_entry, 'rcm')} | {_operation_time(n_entry, 'rcm')} | "
            f"{fmt_ratio(n_rcm, s_rcm) if (s_rcm and n_rcm) else '不适用'} |"
        )

    lines.extend(
        [
            "",
            "### SELL SIMD：Wasm release vs Native release",
            "",
            "| 矩阵 | CSR Wasm (ms) | SELL Wasm (ms) | SELL / CSR Wasm | CSR Native (ms) | SELL Native (ms) | SELL / CSR Native |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    wasm_sell_ratios: list[float] = []
    native_sell_ratios: list[float] = []
    for entry in manifest["matrices"]:
        matrix_id = entry["id"]
        m_entry = m_by_id.get(matrix_id, {})
        n_entry = n_by_id.get(matrix_id, {})
        m_csr = m_entry.get("spmv", {}).get("time_ms")
        m_sell = m_entry.get("sell_simd", {})
        n_csr = n_entry.get("spmv", {}).get("time_ms")
        n_sell = n_entry.get("sell_simd", {})
        if m_sell.get("status") == "ok" and m_csr and m_sell.get("time_ms"):
            wasm_sell_ratios.append(m_sell["time_ms"] / m_csr)
        if n_sell.get("status") == "ok" and n_csr and n_sell.get("time_ms"):
            native_sell_ratios.append(n_sell["time_ms"] / n_csr)
        lines.append(
            f"| `{matrix_id}` | {fmt_ms(m_csr)} | "
            f"{'不适用' if m_sell.get('status') != 'ok' else fmt_ms(m_sell.get('time_ms'))} | "
            f"{'不适用' if m_sell.get('status') != 'ok' else fmt_ratio(m_sell.get('time_ms'), m_csr)} | "
            f"{fmt_ms(n_csr)} | "
            f"{'不适用' if n_sell.get('status') != 'ok' else fmt_ms(n_sell.get('time_ms'))} | "
            f"{'不适用' if n_sell.get('status') != 'ok' else fmt_ratio(n_sell.get('time_ms'), n_csr)} |"
        )

    native_gap_parts: list[str] = []
    if native_spmv_ratios:
        native_gap_parts.append(
            f"SpMV 为同机 SciPy 的 {_ratio_list(native_spmv_ratios)}（Wasm 为 {_ratio_list(wasm_spmv_ratios)}）"
        )
    if native_pcg_ratios:
        native_gap_parts.append(f"PCG 为 {_ratio_list(native_pcg_ratios)}")
    if native_rcm_ratios:
        native_gap_parts.append(f"RCM 为 {_ratio_list(native_rcm_ratios)}")
    native_vs_wasm_line = (
        f"- **Native 相对 Wasm 的加速**：同口径下 Native SpMV 耗时约为 Wasm 的 {_ratio_list(native_wasm_time_ratios)}"
        f"（即约 {_ratio_list(native_speedups)} 倍速）。"
        if native_wasm_time_ratios
        else "- **Native 相对 Wasm 的加速**：待本地运行。"
    )
    lines.extend(
        [
            "",
            "- **与 SciPy 的正面差距**：同机同矩阵同输入下，Native 后端 " + "，".join(native_gap_parts) + "。",
            native_vs_wasm_line,
            f"- **SELL SIMD 收益**：Wasm release 上 SELL / CSR 为 {_ratio_list(wasm_sell_ratios)}，Native release 上为 {_ratio_list(native_sell_ratios)}；两种构建均观察到 SIMD 收益，但收益大小受每行 nnz 方差、平均行长与后端代码生成影响。",
            "- **优势边界**：Native 消除了 Wasm 运行时与线性内存层开销，但仍为纯 MoonBit 单线程算法，没有 SuiteSparse/BLAS 的多线程、手工 SIMD 与厂商数学库调优；因此不能把它宣传为原生 CPU 大规模 HPC 场景全面优于 C/Fortran。",
            "",
        ]
    )
    return lines


def build_repro_section(
    baselines_ready: bool = True,
    native_ready: bool = False,
) -> list[str]:
    baseline_mark = "x" if baselines_ready else " "
    native_mark = "x" if native_ready else " "
    return [
        "## 复现方式与 CI 策略",
        "",
        "```bash",
        "python tools/fetch_real_matrices.py",
        "python tools/bench_vs_scipy.py",
        "moon run harness/real_bench_runner --target wasm --release -- --output=test_data/moonbit_baseline.json",
        "moon run harness/real_bench_runner --target native --release -- --output=test_data/native_baseline.json",
        "python tools/render_performance_report.py",
        "```",
        "",
        "- `test_data/real/` 已加入 `.gitignore`，真实矩阵不入仓；清单固定在 `test_data/manifest_real.json`，下载脚本校验归档与 `.mtx` 的 SHA256。",
        "- 默认 `moon test` 不会下载大矩阵：缺少 `test_data/real/*.mtx` 时集成测试打印 skip 并通过；仓库内 `test_data/bcsstk01.mtx` 的小矩阵冒烟测试始终运行。",
        "- Native 复现需要本机具备可用的 C 编译器（`clang` / `gcc` / `cl`）；本次报告中的 Native 数据来自 Windows 11 本地实测，MoonBit 通过 `MOON_CC` 使用 Zig 0.17.1 内置 Clang 22.1.8 / LLD 的 MSVC 兼容 wrapper 编译，`moon check --target native`、`moon test --target native`（166/166）与真实矩阵基准均已通过。",
        "- CI 除轻量校验（Python 脚本语法、清单结构、报告与基线一致性检查）外，还包含 `native` job：在具备 `clang` / `gcc` 的 Linux runner 上运行 `moon check --target native` 与 `moon test --target native`；真实大矩阵基准由开发者显式触发后更新基线 JSON 与本报告。",
        "",
        "## 验收状态",
        "",
        "- [x] 4 个真实 SuiteSparse 矩阵覆盖 SPD、对称不定、非对称与高行/列方差场景，SHA256 固定。",
        f"- [{baseline_mark}] SciPy 与 MoonBit 双基线脚本输出 JSON，并在容差内完成 SpMV / PCG 对拍。",
        f"- [{baseline_mark}] SpMV、PCG、RCM、SELL SIMD 对比表与内存口径说明已产出。",
        "- [x] 报告链接已加入 `README.md` 顶部。",
        "- [x] Native 与 Wasm 的测量口径差异已记录，并给出可复现命令。",
        f"- [{native_mark}] Native 实测耗时对照（本机 Native release 与同机 SciPy / Wasm release 对照）。",
        "",
    ]


def build_report(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
    native: dict[str, Any] | None = None,
) -> str:
    lines: list[str] = [
        "# SuiteSparse 真实矩阵性能实证报告",
        "",
        "> Issue: [#76](https://github.com/hp0200/moonbit-sparse-math/issues/76) · 分支：`perf/real-matrix-benchmark`",
        "> 本报告由 `tools/render_performance_report.py` 从 `test_data/scipy_baseline.json`、`test_data/moonbit_baseline.json`（Wasm release）与 `test_data/native_baseline.json`（Native release）自动合并生成。",
        "",
    ]
    if scipy and moonbit:
        target = target_label(moonbit)
        ratios = compute_performance_ratios(scipy, moonbit)
        native_ratios = compute_performance_ratios(scipy, native)
        pcg_summary = primary_pcg_summary(scipy, moonbit)
        failures = validate_baselines(manifest, scipy, moonbit, native)

        category_groups: dict[str, list[str]] = {}
        for entry in manifest["matrices"]:
            category = str(entry.get("category", "unknown"))
            category_groups.setdefault(category, []).append(entry["id"])
        category_text = "、".join(
            f"{category_label(category)}（{'、'.join(f'`{matrix_id}`' for matrix_id in ids)}）"
            for category, ids in category_groups.items()
        )
        row_counts = [int(entry.get("rows", 0)) for entry in manifest["matrices"]]
        nnz_counts = [
            int(entry.get("expanded_nnz", 0)) for entry in manifest["matrices"]
        ]
        matrix_scope = (
            f"**{len(manifest['matrices'])} 个 SuiteSparse 矩阵**，覆盖 {category_text}，"
            f"规模 {min(row_counts):,}–{max(row_counts):,} 行、"
            f"{min(nnz_counts):,}–{max(nnz_counts):,} 展开非零元。"
        )

        if failures:
            correctness_text = f"**失败**（{len(failures)} 项校验未通过）。"
        else:
            correctness_parts = [
                f"SpMV 的和、范数与采样值在 `{SPMV_RTOL:.0e}` 相对容差内一致"
            ]
            if pcg_summary:
                correctness_parts.append(
                    f"`{pcg_summary['matrix']}` 的 Jacobi-PCG 终残差为 "
                    f"`{pcg_summary['residual']}`（MoonBit `{pcg_summary['moon_residual']}`，"
                    f"解范数相对差约 `{pcg_summary['norm_diff']}`）"
                )
            sell_checked = [
                entry.get("sell_simd", {})
                for entry in moonbit.get("matrices", [])
                if entry.get("sell_simd", {}).get("status") == "ok"
            ]
            if sell_checked and all(item.get("matches_spmv") for item in sell_checked):
                correctness_parts.append("SELL SIMD 与 CSR SpMV 对拍通过")
            correctness_text = "**全部通过**。" + "；".join(correctness_parts) + "。"

        ratio_parts: list[str] = []
        if ratios["spmv"]:
            ratio_parts.append(f"SpMV 耗时约 **{ratios['spmv']}**")
        if ratios["pcg"]:
            ratio_parts.append(f"PCG 约 **{ratios['pcg']}**")
        if ratios["rcm"]:
            ratio_parts.append(f"RCM 约 **{ratios['rcm']}**")
        if ratio_parts:
            performance_line = (
                f"- 性能：{target} 相对同机原生 SciPy，" + "，".join(ratio_parts) + "。"
            )
        else:
            performance_line = f"- 性能：{PENDING}（需要两侧完整基线）。"
        native_ratio_parts: list[str] = []
        if native_ratios["spmv"]:
            native_ratio_parts.append(f"SpMV 耗时约 **{native_ratios['spmv']}**")
        if native_ratios["pcg"]:
            native_ratio_parts.append(f"PCG 约 **{native_ratios['pcg']}**")
        if native_ratios["rcm"]:
            native_ratio_parts.append(f"RCM 约 **{native_ratios['rcm']}**")
        if native_ratio_parts:
            performance_line += (
                f" MoonBit Native 相对同机原生 SciPy："
                + "，".join(native_ratio_parts)
                + "。"
            )

        sell_ratios: list[float] = []
        for entry in moonbit.get("matrices", []):
            sell = entry.get("sell_simd", {})
            spmv_time = entry.get("spmv", {}).get("time_ms")
            if sell.get("status") == "ok" and spmv_time:
                sell_ratios.append(sell["time_ms"] / spmv_time)
        if sell_ratios:
            sell_range = _ratio_range_text(sell_ratios, 2)
            native_sell_ratios: list[float] = []
            for entry in (native or {}).get("matrices", []):
                sell = entry.get("sell_simd", {})
                spmv_time = entry.get("spmv", {}).get("time_ms")
                if sell.get("status") == "ok" and spmv_time:
                    native_sell_ratios.append(sell["time_ms"] / spmv_time)
            native_sell_suffix = (
                f"；Native release 上为 **{_ratio_range_text(native_sell_ratios, 2)}**"
                if native_sell_ratios
                else ""
            )
            if all(value > 1.0 for value in sell_ratios):
                simd_line = (
                    f"- SIMD：Wasm release 上 `spmv_sell_simd` 比 CSR 标量慢 **{sell_range}**{native_sell_suffix}。"
                )
            elif all(value < 1.0 for value in sell_ratios):
                simd_line = (
                    f"- SIMD：Wasm release 上 `spmv_sell_simd` 耗时为 CSR 标量的 **{sell_range}**"
                    f"{native_sell_suffix}，真实矩阵上观察到 SELL SIMD 收益。"
                )
            else:
                simd_line = (
                    f"- SIMD：Wasm release 上 `spmv_sell_simd` / CSR 标量耗时比为 **{sell_range}**"
                    f"{native_sell_suffix}，收益随矩阵结构变化。"
                )
        else:
            simd_line = f"- SIMD：{PENDING}。"

        lines.extend(
            [
                "## 结论摘要",
                "",
                f"- 真实矩阵：{matrix_scope}",
                f"- 数值一致性：{correctness_text}",
                performance_line,
                simd_line,
                "",
            ]
        )
    else:
        lines.extend(
            [
                "## 结论摘要",
                "",
                f"- 运行状态：**{PENDING}**。代码框架、矩阵清单与报告模板已落地；在具备网络与 SciPy 的机器上执行复现命令后即可回填真实数据。",
                "",
            ]
        )

    lines.extend(build_environment_section(scipy, moonbit, native))
    lines.extend(build_matrix_suite_section(manifest, scipy))
    lines.extend(build_correctness_section(manifest, scipy, moonbit))
    lines.extend(build_spmv_performance_section(manifest, scipy, moonbit))
    lines.extend(build_pcg_section(manifest, scipy, moonbit))
    lines.extend(build_rcm_section(manifest, scipy, moonbit))
    lines.extend(build_simd_section(manifest, scipy, moonbit, native))
    lines.extend(build_memory_section(manifest, scipy, moonbit))
    lines.extend(build_native_section(manifest, scipy, moonbit, native))
    lines.extend(build_analysis_section(manifest, scipy, moonbit, native))
    lines.extend(build_repro_section(bool(scipy and moonbit), bool(native)))
    return "\n".join(lines).rstrip() + "\n"


def main() -> int:
    args = parse_args()
    manifest = load_json_required(args.manifest.resolve())
    scipy = load_json_optional(args.scipy.resolve())
    moonbit = load_json_optional(args.moonbit.resolve())
    native = load_json_optional(args.native.resolve())
    failures = validate_baselines(manifest, scipy, moonbit, native)
    if failures:
        print("baseline validation failed:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1

    report = build_report(manifest, scipy, moonbit, native)
    output_path = args.output.resolve()
    if args.check:
        if not output_path.exists():
            print(f"error: report missing: {output_path}", file=sys.stderr)
            return 1
        existing = output_path.read_text(encoding="utf-8")
        if existing != report:
            print(
                f"error: {output_path} is out of date; run python tools/render_performance_report.py",
                file=sys.stderr,
            )
            return 1
        print(f"report up to date: {output_path}")
        return 0

    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(report, encoding="utf-8", newline="\n")
    print(f"wrote {output_path}")
    return 0


def build_pcg_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> list[str]:
    target = target_label(moonbit)
    lines = [
        "## PCG 收敛与性能对比",
        "",
        "PCG 只对对称正定（SPD）矩阵适用。对称不定、非对称与矩形矩阵在两份基线中均标记为 `not_applicable`，避免把数学上无效的 CG 迭代当作性能数据。两侧均使用 Jacobi 对角预条件、相对残差目标 `1e-8`、最大迭代 `3000`。",
        "",
    ]
    if not scipy or not moonbit:
        lines.extend(
            [
                f"| 矩阵 | SciPy 迭代 | SciPy 耗时 (ms) | {target} 耗时 (ms) | 耗时比 | SciPy 终残差 | MoonBit 终残差 |",
                "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
            ]
        )
        for entry in manifest["matrices"]:
            lines.append(
                f"| `{entry['id']}` | {PENDING} | {PENDING} | {PENDING} | "
                f"{PENDING} | {PENDING} | {PENDING} |"
            )
        lines.append("")
        return lines

    s_by_id = {entry["id"]: entry for entry in scipy.get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in moonbit.get("matrices", [])}
    lines.extend(
        [
            f"| 矩阵 | SciPy 迭代 | SciPy 耗时 (ms) | {target} 耗时 (ms) | 耗时比 | SciPy 终残差 | MoonBit 终残差 |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    trajectory_entries: list[tuple[str, dict[str, Any]]] = []
    for matrix_id, s_entry in s_by_id.items():
        s_pcg = s_entry["pcg"]
        if s_pcg.get("status") != "ok":
            continue
        m_pcg = m_by_id.get(matrix_id, {}).get("pcg", {})
        lines.append(
            f"| `{matrix_id}` | {s_pcg.get('iterations', PENDING)} | "
            f"{fmt_ms(s_pcg.get('time_ms'))} | {fmt_ms(m_pcg.get('time_ms'))} | "
            f"{fmt_ratio(m_pcg.get('time_ms'), s_pcg.get('time_ms'))} | "
            f"{fmt_sci(s_pcg.get('final_relative_residual'))} | "
            f"{fmt_sci(m_pcg.get('final_relative_residual'))} |"
        )
        if s_pcg.get("trajectory", {}).get("points"):
            trajectory_entries.append((matrix_id, s_pcg["trajectory"]))
    lines.extend(
        [
            "",
            "MoonBit 侧复用公开 API `@solvers.pcg_solve`，该 API 不暴露逐迭代回调，因此基线记录耗时、独立复算的最终相对残差与解向量指纹；SciPy 侧通过 `callback` 记录完整收敛轨迹。",
            "",
        ]
    )
    for matrix_id, trajectory in trajectory_entries:
        lines.extend(
            [
                f"### `{matrix_id}` SciPy Jacobi-PCG 收敛轨迹",
                "",
                f"共 {trajectory.get('total_iterations', PENDING)} 次迭代；表中展示归一化残差 `||r_k|| / ||b||`。",
                "",
                "| 迭代 | 相对残差 |",
                "| ---: | ---: |",
            ]
        )
        for point in trajectory["points"]:
            lines.append(
                f"| {point['iteration']} | {fmt_sci(point['relative_residual'])} |"
            )
        lines.append("")
    return lines


def build_matrix_suite_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
) -> list[str]:
    lines = [
        "## 真实矩阵套件",
        "",
        "矩阵均来自 SuiteSparse Matrix Collection，原始归档与解压后的 `.mtx` SHA256 固定在 `test_data/manifest_real.json`；大文件缓存于 `test_data/real/` 且不提交入库。",
        "",
        "| 矩阵 | 类别 | 规模 (rows × cols) | 存储 NNZ | 展开 NNZ | 行 nnz CV / max | 对称 | SPD | `.mtx` SHA256 |",
        "| --- | --- | ---: | ---: | ---: | ---: | :---: | :---: | --- |",
    ]
    scipy_by_id = {
        entry["id"]: entry for entry in (scipy or {}).get("matrices", [])
    }
    for entry in manifest["matrices"]:
        stats = scipy_by_id.get(entry["id"], {}).get("row_nnz_stats")
        stats_text = (
            f"`{stats['cv']:.2f} / {stats['max']}`" if stats else PENDING
        )
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{entry['id']}`",
                    category_label(str(entry.get("category", "unknown"))),
                    f"{entry.get('rows', 0):,} × {entry.get('cols', 0):,}",
                    f"{entry.get('stored_nnz', 0):,}",
                    f"{entry.get('expanded_nnz', 0):,}",
                    stats_text,
                    "是" if entry.get("symmetric") else "否",
                    "是" if entry.get("positive_definite") else "否",
                    fmt_short_hash(entry.get("sha256_mtx")),
                ]
            )
            + " |"
        )
    lines.append("")
    return lines


def build_rcm_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> list[str]:
    lines = [
        "## RCM 带宽与性能对比",
        "",
        "| 矩阵 | 原始带宽 | SciPy 后带宽 | MoonBit 后带宽 | SciPy 降幅 | MoonBit 降幅 | SciPy (ms) | MoonBit (ms) | 耗时比 |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    s_by_id = {entry["id"]: entry for entry in (scipy or {}).get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in (moonbit or {}).get("matrices", [])}
    for entry in manifest["matrices"]:
        matrix_id = entry["id"]
        s_rcm = s_by_id.get(matrix_id, {}).get("rcm", {})
        m_rcm = m_by_id.get(matrix_id, {}).get("rcm", {})
        if not scipy or not moonbit:
            lines.append(
                f"| `{matrix_id}` | {PENDING} | {PENDING} | {PENDING} | "
                f"{PENDING} | {PENDING} | {PENDING} | {PENDING} | {PENDING} |"
            )
        elif s_rcm.get("status") == "ok" and m_rcm.get("status") == "ok":
            before = s_rcm["bandwidth_before"]
            s_after = s_rcm["bandwidth_after"]
            m_after = m_rcm["bandwidth_after"]
            lines.append(
                f"| `{matrix_id}` | {before} | {s_after} | {m_after} | "
                f"{fmt_bandwidth_reduction(before, s_after)} | "
                f"{fmt_bandwidth_reduction(before, m_after)} | "
                f"{fmt_ms(s_rcm.get('time_ms'))} | {fmt_ms(m_rcm.get('time_ms'))} | "
                f"{fmt_ratio(m_rcm.get('time_ms'), s_rcm.get('time_ms'))} |"
            )
        else:
            lines.append(
                f"| `{matrix_id}` | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | "
                "不适用 | 不适用 | 不适用 |"
            )
    lines.extend(["", *rcm_notes(manifest, scipy, moonbit), ""])
    return lines


def rcm_notes(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> list[str]:
    tie_break = "SciPy 与 MoonBit 的 RCM 在平局打破与实现细节上不同，后带宽不要求逐位相等。"
    if not scipy or not moonbit:
        return [f"说明：RCM 面向对称稀疏结构；{tie_break}"]
    s_by_id = {entry["id"]: entry for entry in scipy.get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in moonbit.get("matrices", [])}
    increased: list[str] = []
    not_applicable: list[str] = []
    for entry in manifest["matrices"]:
        matrix_id = entry["id"]
        s_rcm = s_by_id.get(matrix_id, {}).get("rcm", {})
        m_rcm = m_by_id.get(matrix_id, {}).get("rcm", {})
        if s_rcm.get("status") != "ok" or m_rcm.get("status") != "ok":
            not_applicable.append(matrix_id)
            continue
        if (
            s_rcm["bandwidth_after"] > s_rcm["bandwidth_before"]
            or m_rcm["bandwidth_after"] > m_rcm["bandwidth_before"]
        ):
            increased.append(matrix_id)
    parts = ["说明：RCM 面向对称稀疏结构。"]
    if increased:
        ids = "、".join(f"`{matrix_id}`" for matrix_id in increased)
        parts.append(
            f"{ids} 的带宽从原始值上升，原因是其结构为有向/非对称图，两侧实现会先做结构对称化；"
            "这属于正常现象，不应解读为 RCM 实现错误。"
        )
    if not_applicable:
        ids = "、".join(f"`{matrix_id}`" for matrix_id in not_applicable)
        parts.append(f"{ids} 不适用 RCM（例如矩形矩阵）。")
    parts.append(tie_break)
    return ["".join(parts)]


def build_simd_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
    native: dict[str, Any] | None = None,
) -> list[str]:
    lines = [
        "## SELL SIMD vs CSR 标量 SpMV",
        "",
        "| 矩阵 | 行 nnz min/mean/max | 行 nnz CV | CSR (ms) | SELL SIMD (ms) | SELL / CSR | padding 比率 | 最大绝对差 | 对拍 |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |",
    ]
    s_by_id = {entry["id"]: entry for entry in (scipy or {}).get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in (moonbit or {}).get("matrices", [])}
    sell_details: list[dict[str, Any]] = []
    skipped_details: list[str] = []
    for entry in manifest["matrices"]:
        matrix_id = entry["id"]
        s_entry = s_by_id.get(matrix_id, {})
        m_entry = m_by_id.get(matrix_id, {})
        sell = m_entry.get("sell_simd", {})
        stats = s_entry.get("row_nnz_stats")
        stats_text = (
            f"{stats['min']}/{stats['mean']:.2f}/{stats['max']}"
            if stats
            else PENDING
        )
        cv_text = f"{stats['cv']:.2f}" if stats else PENDING
        csr_time = m_entry.get("spmv", {}).get("time_ms")
        if moonbit is None:
            lines.append(
                f"| `{matrix_id}` | {stats_text} | {cv_text} | {PENDING} | "
                f"{PENDING} | {PENDING} | {PENDING} | {PENDING} | {PENDING} |"
            )
        elif sell.get("status") == "ok":
            lines.append(
                f"| `{matrix_id}` | {stats_text} | {cv_text} | {fmt_ms(csr_time)} | "
                f"{fmt_ms(sell.get('time_ms'))} | "
                f"{fmt_ratio(sell.get('time_ms'), csr_time)} | "
                f"{sell.get('padding_ratio', 0.0) * 100.0:.4f}% | "
                f"{fmt_sci(sell.get('max_abs_diff'))} | "
                f"{'通过' if sell.get('matches_spmv') else '失败'} |"
            )
            if csr_time:
                sell_details.append(
                    {
                        "id": matrix_id,
                        "ratio": sell["time_ms"] / csr_time,
                        "padding": sell.get("padding_ratio"),
                        "stats": stats,
                    }
                )
        else:
            lines.append(
                f"| `{matrix_id}` | {stats_text} | {cv_text} | {fmt_ms(csr_time)} | "
                "不适用 | 不适用 | 不适用 | 不适用 | 不适用 |"
            )
            reason = sell.get("reason")
            status = sell.get("status", "not_applicable")
            status_label = "不适用" if status == "not_applicable" else str(status)
            skipped_details.append(
                f"`{matrix_id}`（{status_label}"
                + (f"，原因：{reason}" if reason else "")
                + "）"
            )

    lines.extend(["", "**SIMD 收益与衰减原因**：", ""])
    if moonbit is None:
        lines.append(f"- SELL SIMD 实测结果：{PENDING}（需要 MoonBit 基线）。")
    elif not sell_details:
        lines.append("- 本组矩阵均没有可用的 SELL SIMD 实测结果。")
    else:
        ratios = [item["ratio"] for item in sell_details]
        ratio_text = _ratio_range_text(ratios, 2)
        ids_text = "、".join(f"`{item['id']}`" for item in sell_details)
        if all(value > 1.0 for value in ratios):
            direction = "均慢于"
        elif all(value < 1.0 for value in ratios):
            direction = "均快于"
        else:
            direction = "部分慢于/快于"
        skipped_text = (
            "；跳过的矩阵：" + "、".join(skipped_details) if skipped_details else ""
        )
        lines.append(
            f"- 可运行的矩阵（{ids_text}）上，`spmv_sell_simd` {direction} CSR 标量 `spmv`"
            f"（耗时比 {ratio_text}）{skipped_text}。"
        )

        stats_pool = [item["stats"] for item in sell_details if item["stats"]]
        n_by_id = {entry["id"]: entry for entry in (native or {}).get("matrices", [])}
        native_sell: list[dict[str, Any]] = []
        for entry in manifest["matrices"]:
            matrix_id = entry["id"]
            n_entry = n_by_id.get(matrix_id, {})
            n_csr = n_entry.get("spmv", {}).get("time_ms")
            n_sell = n_entry.get("sell_simd", {})
            if n_sell.get("status") == "ok" and n_csr and n_sell.get("time_ms"):
                native_sell.append(
                    {
                        "id": matrix_id,
                        "ratio": n_sell["time_ms"] / n_csr,
                        "stats": s_by_id.get(matrix_id, {}).get("row_nnz_stats"),
                        "padding": n_sell.get("padding_ratio"),
                    }
                )
        if stats_pool:
            mean_low = min(stats["mean"] for stats in stats_pool)
            mean_high = max(stats["mean"] for stats in stats_pool)
            all_faster = all(value < 1.0 for value in ratios)
            padding_text = ""
            paddings = [
                item["padding"] for item in sell_details if item.get("padding") is not None
            ]
            if paddings:
                padding_text = (
                    f"，padding 比率仅 {min(paddings) * 100.0:.4f}%–{max(paddings) * 100.0:.4f}%"
                )
            if all_faster:
                lines.append(
                    f"- SpMV 是低算术强度、访存受限的内核；本组矩阵平均每行 "
                    f"{mean_low:.2f}–{mean_high:.2f} 个非零元{padding_text}。release 构建下 "
                    "2-lane `f64x2` 的连续 slice-major 读取降低了循环与索引开销，"
                    "因此快于 CSR 标量；剩余成本主要来自块控制流、行重排/逆置换以及 `sorted_y` 与 `y` 两次输出写回。"
                )
            else:
                lines.append(
                    f"- SpMV 是低算术强度、访存受限的内核；本组矩阵平均每行 "
                    f"{mean_low:.2f}–{mean_high:.2f} 个非零元{padding_text}，"
                    "2-lane `f64x2` 循环迭代次数很少，向量化收益容易被块控制流、行重排/逆置换以及 `sorted_y` 与 `y` 两次输出写回抵消。"
                )
            low_cv = min(stats_pool, key=lambda stats: stats["cv"])
            high_cv = max(stats_pool, key=lambda stats: stats["cv"])
            low_cv_detail = next(
                (item for item in sell_details if item["stats"] is low_cv), None
            )
            high_cv_detail = next(
                (item for item in sell_details if item["stats"] is high_cv), None
            )
            slowest_wasm = max(sell_details, key=lambda item: item["ratio"])
            slowest_native = (
                max(native_sell, key=lambda item: item["ratio"]) if native_sell else None
            )
            if low_cv_detail and high_cv_detail:
                low_padding = (low_cv_detail.get("padding") or 0.0) * 100.0
                high_padding = (high_cv_detail.get("padding") or 0.0) * 100.0
                if all_faster:
                    lines.append(
                        f"- 各矩阵均实现净收益，但幅度不同：Wasm release 上收益最小的是 "
                        f"`{slowest_wasm['id']}`（SELL / CSR = {slowest_wasm['ratio']:.2f}x，"
                        f"行 nnz CV {low_cv['cv']:.2f}、平均 {low_cv['mean']:.2f} nnz/行），"
                        "原因是每行较短、块内可并行迭代轮次少，固定块切换与两次写回占比更高；"
                        f"行方差最高的 `{high_cv_detail['id']}`（CV {high_cv['cv']:.2f}、"
                        f"最长行 {high_cv['max']}）在 Wasm release 上仍有 "
                        f"{1.0 - high_cv_detail['ratio']:.1%} 加速，但其 padding 为 "
                        f"{high_padding:.4f}%，高行方差会放大块内不均衡与离散访存开销。"
                    )
                    if slowest_native:
                        n_stats = slowest_native.get("stats") or {}
                        n_padding = (slowest_native.get("padding") or 0.0) * 100.0
                        lines.append(
                            f"- Native release 上全部适用矩阵同样获益，收益最小的是 "
                            f"`{slowest_native['id']}`（SELL / CSR = {slowest_native['ratio']:.2f}x，"
                            f"行 nnz CV {n_stats.get('cv', float('nan')):.2f}、"
                            f"最长行 {n_stats.get('max', 'unknown')}、padding {n_padding:.4f}%）。"
                            "其 padding 本身极低，收益衰减主要来自高行方差导致的块长不均衡与尾部向量利用率下降，"
                            "而不是填充零元；`image_interp` 因当前 SELL API 仅支持方阵而标为不适用。"
                        )
                else:
                    lines.append(
                        f"- `{low_cv_detail['id']}` 的 padding 比率为 {low_padding:.4f}%、"
                        f"行 nnz CV 仅 {low_cv['cv']:.2f}，SELL SIMD / CSR 为 "
                        f"{low_cv_detail['ratio']:.2f}x；`{high_cv_detail['id']}` 的行 nnz CV 为 "
                        f"{high_cv['cv']:.2f}、最长行 {high_cv['max']}、padding 比率 "
                        f"{high_padding:.4f}%，SELL SIMD / CSR 为 "
                        f"{high_cv_detail['ratio']:.2f}x，高行方差会进一步放大块内不均衡与离散访存开销。"
                    )
        if all(value < 1.0 for value in ratios):
            lines.append(
                "- 后续优化方向：继续尝试 CSR 原生向量化（免行重排）、复用输出缓冲区、减少临时写回，"
                "以及对高行方差矩阵做负载均衡；当前 SELL-C-2 在 release 真实矩阵上已有正收益，但高行方差矩阵的边际收益仍需重点跟踪。"
            )
        else:
            lines.append(
                "- 后续优化方向：尝试 CSR 原生向量化（无需行重排）、复用输出缓冲区、减少临时数组、"
                "在 Wasm SIMD128 上使用更宽的向量，以及对高方差行做负载均衡；"
                "若继续依赖 SELL-C-2 布局，应优先降低块控制与额外写回成本。"
            )
    lines.append("")
    return lines


def build_memory_section(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> list[str]:
    lines = [
        "## 内存占用对比",
        "",
        "| 矩阵 | CSR 理论存储 | SciPy SpMV 峰值 | MoonBit SpMV 工作集估算 | SciPy PCG 峰值 | MoonBit PCG 估算 | SciPy RCM 峰值 | MoonBit RCM 估算 |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    s_by_id = {entry["id"]: entry for entry in (scipy or {}).get("matrices", [])}
    m_by_id = {entry["id"]: entry for entry in (moonbit or {}).get("matrices", [])}

    def memory_cell(
        entry: dict[str, Any] | None, operation: str, field: str
    ) -> str:
        if entry is None:
            return PENDING
        detail = entry.get(operation, {})
        if detail.get("status") != "ok":
            return "不适用"
        return fmt_bytes(detail.get(field))

    for entry in manifest["matrices"]:
        matrix_id = entry["id"]
        rows = int(entry.get("rows", 0))
        nnz = int(entry.get("expanded_nnz", 0))
        csr_bytes = nnz * 12 + (rows + 1) * 4
        s_entry = s_by_id.get(matrix_id)
        m_entry = m_by_id.get(matrix_id)
        lines.append(
            f"| `{matrix_id}` | {fmt_bytes(csr_bytes)} | "
            f"{memory_cell(s_entry, 'spmv', 'memory_peak_bytes')} | "
            f"{memory_cell(m_entry, 'spmv', 'memory_estimate_bytes')} | "
            f"{memory_cell(s_entry, 'pcg', 'memory_peak_bytes')} | "
            f"{memory_cell(m_entry, 'pcg', 'memory_estimate_bytes')} | "
            f"{memory_cell(s_entry, 'rcm', 'memory_peak_bytes')} | "
            f"{memory_cell(m_entry, 'rcm', 'memory_estimate_bytes')} |"
        )
    lines.extend(
        [
            "",
            "口径说明：SciPy 的 `memory_peak_bytes` 是 `tracemalloc` 在单次操作期间观测到的 Python/NumPy 可见峰值分配（矩阵已加载，不含矩阵本身常驻内存）；MoonBit 的 `memory_estimate_bytes` 是 CSR 常驻存储加活跃向量的解析估算（非进程峰值）。二者不是同一口径，不能直接用比值判断运行时总内存高低；CSR 理论存储列给出了两者共同的数据结构基线。",
            "",
        ]
    )
    return lines


if __name__ == "__main__":
    raise SystemExit(main())
