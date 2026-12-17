#!/usr/bin/env python3
"""Merge SciPy and MoonBit real-matrix baselines into a Markdown report.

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


def validate_baselines(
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


def build_environment_section(
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> list[str]:
    lines = ["## 实测环境", ""]
    if scipy is None and moonbit is None:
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
        lines.extend(
            [
                f"- MoonBit 基线目标：`{moonbit.get('target', 'unknown')}`，计时器：`{moonbit.get('timer', 'env.now (ms)')}`，生成时间（UTC）：`{timestamp_text}`",
                "- MoonBit 与 SciPy 使用同一确定性向量 `x[i] = (i % 5) - 2`；两份基线均排除矩阵文件读取/解析时间，只测计算内核。",
            ]
        )
    else:
        lines.append(f"- MoonBit 基线：**{PENDING}**")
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
        measurement_note = (
            f"{target} 当前测量使用 `{raw_target}` 目标，计时方式：`{timer}`。"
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
) -> list[str]:
    target = target_label(moonbit)
    ratios = compute_performance_ratios(scipy, moonbit)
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
        ratio_parts.append(f"SpMV 耗时是同机原生 SciPy 的约 {ratios['spmv']}")
    if ratios["pcg"]:
        ratio_parts.append(f"Jacobi-PCG 约 {ratios['pcg']}")
    if ratios["rcm"]:
        ratio_parts.append(f"RCM 约 {ratios['rcm']}")
    if ratio_parts:
        raw_gap_line = (
            f"- **原始算力差距**：在本次真实矩阵上，{target} 的 "
            + "，".join(ratio_parts)
            + "。SciPy/SuiteSparse 长期针对 C/Fortran 内核、内存访问和编译器向量化调优；"
            "纯 MoonBit 单线程实现（尤其 Wasm）不应被宣传为在原生 CPU 大规模 HPC 场景优于 C/Fortran。"
        )
    else:
        raw_gap_line = (
            f"- **原始算力差距**：{PENDING}（需要两侧完整基线）。"
            "纯 MoonBit 单线程实现（尤其 Wasm）不应被宣传为在原生 CPU 大规模 HPC 场景优于 C/Fortran。"
        )

    if moonbit:
        raw_target = str(moonbit.get("target", "unknown"))
        timing_note = (
            f"MoonBit 数据在 `{raw_target}` 目标上测得，计时使用 "
            f"`{moonbit.get('timer', 'env.now (ms)')}`；本次基线未包含原生 MoonBit 对照。"
        )
    else:
        timing_note = f"{PENDING}（需要 MoonBit 基线）。"
    measurement_line = (
        f"- **本次测量口径**：{timing_note}"
        "即便使用原生后端，在缺少多线程、手工 SIMD 和厂商数学库的情况下，"
        "也不应预期其超过 SuiteSparse/BLAS/Fortran。"
    )

    sell_ratios: list[float] = []
    for entry in (moonbit or {}).get("matrices", []):
        sell = entry.get("sell_simd", {})
        csr_time = entry.get("spmv", {}).get("time_ms")
        if sell.get("status") == "ok" and csr_time:
            sell_ratios.append(sell["time_ms"] / csr_time)
    if sell_ratios:
        sell_range = _ratio_range_text(sell_ratios, 2)
        if all(value > 1.0 for value in sell_ratios):
            sell_conclusion = (
                f"本组可运行矩阵上 `spmv_sell_simd` 均慢于 CSR 标量（{sell_range}），"
                "没有观察到 SELL SIMD 收益；在优化前，默认 SpMV 路径应保持 CSR 标量实现。"
            )
        elif all(value < 1.0 for value in sell_ratios):
            sell_conclusion = (
                f"本组可运行矩阵上 `spmv_sell_simd` 耗时为 CSR 标量的 {sell_range}，观察到收益。"
            )
        else:
            sell_conclusion = (
                f"本组可运行矩阵上 `spmv_sell_simd` / CSR 标量耗时比为 {sell_range}，"
                "收益随矩阵结构变化。"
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
        "",
        "### 必须如实说明的边界",
        "",
        raw_gap_line,
        measurement_line,
        "- **场景建议**：端侧/浏览器/离线单次或少量迭代优先 MoonBit Wasm；大规模原生 CPU 的重复迭代、分解与高性能求解仍建议使用 SuiteSparse/SciPy，或通过原生扩展调用 C/Fortran 内核。",
        "",
        "### 局限与后续方向",
        "",
        "- 基线只测计算内核，不包含 Matrix Market 文本解析、矩阵下载和 JSON 序列化；端到端 Web 场景还需要把加载与内存峰值纳入单独测量。",
        f"- MoonBit `pcg_solve` 目前不暴露迭代回调，无法与 SciPy 的逐步收敛轨迹逐一比较；本报告用 `{PCG_RESIDUAL_LIMIT:.0e}` 终残差容差和解向量指纹完成对拍。若后续公开带回调的 PCG，应补齐轨迹对拍。",
        rcm_note,
        f"- SELL-C-2 SIMD：{sell_conclusion}",
        "",
    ]

def build_native_section() -> list[str]:
    return [
        "## Native 与 Wasm 测量口径差异",
        "",
        "当前 `test_data/moonbit_baseline.json` 的实测数据来自 MoonBit Wasm 后端；Native 后端使用系统 C 工具链（`clang` / `gcc` / `cl`）直接编译为宿主 CPU 原生代码，两者的启动开销、内存模型、SIMD 代码生成与运行时环境不同，耗时不能脱离口径直接横比。",
        "",
        "| 对比项 | Wasm 基线 | Native 对照 |",
        "| --- | --- | --- |",
        "| 目标与运行方式 | `wasm` 目标（`moon run` 执行） | `native` 目标（`moon check/test --target native`） |",
        "| 编译工具链 | MoonBit Wasm 后端 | Linux runner 上的 `clang` / `gcc`（或 Windows `cl`） |",
        "| 计时口径 | `@env.now (ms)` 批平均，排除矩阵读取 | 建议复用相同 `harness/real_bench` 与输入向量，单独记录 Native 耗时 |",
        "| 当前 Native 实测数据 | — | **待 CI 补齐** |",
        "",
        "- **口径差异**：Wasm 的耗时包含 Wasm 运行时/线性内存访问特征，Native 耗时反映宿主 CPU 与 C 编译器的优化结果；只有在同一台机器、同一矩阵、同一 `x[i] = (i % 5) - 2` 输入与相同重复次数下分别测量，两组数字才具备可比性。",
        "- **CI 策略**：`.github/workflows/ci.yml` 的 `native` job 仅在使用具备 `clang` 或 `gcc` 的 Linux runner 上执行 `moon check --target native` 与 `moon test --target native`；若 runner 缺少 C 编译器则记录 notice 并优雅跳过，不阻塞流水线。",
        "- **本地状态**：当前本地开发环境未检测到 `clang` / `gcc` / `cl`，因此报告不编造 Native 耗时；待 CI 或具备工具链的机器运行相同真实矩阵 harness 后，再补充 Native 对照列并注明编译器版本与 CPU 信息。",
        "- **优势边界**：Native 后端能直接使用宿主 CPU 与 C 工具链，但核心算法仍是纯 MoonBit 单线程实现；在大规模原生 HPC 场景中，不应预期其全面超过 SuiteSparse/BLAS/Fortran 等长期调优的 C/Fortran 库。",
        "",
    ]


def build_repro_section(baselines_ready: bool = True) -> list[str]:
    baseline_mark = "x" if baselines_ready else " "
    return [
        "## 复现方式与 CI 策略",
        "",
        "```bash",
        "python tools/fetch_real_matrices.py",
        "python tools/bench_vs_scipy.py",
        "moon run harness/real_bench_runner -- --output=test_data/moonbit_baseline.json",
        "python tools/render_performance_report.py",
        "```",
        "",
        "- `test_data/real/` 已加入 `.gitignore`，真实矩阵不入仓；清单固定在 `test_data/manifest_real.json`，下载脚本校验归档与 `.mtx` 的 SHA256。",
        "- 默认 `moon test` 不会下载大矩阵：缺少 `test_data/real/*.mtx` 时集成测试打印 skip 并通过；仓库内 `test_data/bcsstk01.mtx` 的小矩阵冒烟测试始终运行。",
        "- CI 除轻量校验（Python 脚本语法、清单结构、报告与基线一致性检查）外，还包含 `native` job：在具备 `clang` / `gcc` 的 Linux runner 上运行 `moon check --target native` 与 `moon test --target native`，缺少 C 编译器时优雅跳过；真实大矩阵基准由开发者显式触发后更新基线 JSON 与本报告。",
        "",
        "## 验收状态",
        "",
        "- [x] 4 个真实 SuiteSparse 矩阵覆盖 SPD、对称不定、非对称与高行/列方差场景，SHA256 固定。",
        f"- [{baseline_mark}] SciPy 与 MoonBit 双基线脚本输出 JSON，并在容差内完成 SpMV / PCG 对拍。",
        f"- [{baseline_mark}] SpMV、PCG、RCM、SELL SIMD 对比表与内存口径说明已产出。",
        "- [x] 报告链接已加入 `README.md` 顶部。",
        "- [x] Native 与 Wasm 的测量口径差异已记录，并给出 CI 补齐路径。",
        "- [ ] Native 实测耗时对照（待 CI 补齐）。",
        "",
    ]


def build_report(
    manifest: dict[str, Any],
    scipy: dict[str, Any] | None,
    moonbit: dict[str, Any] | None,
) -> str:
    lines: list[str] = [
        "# SuiteSparse 真实矩阵性能实证报告",
        "",
        "> Issue: [#76](https://github.com/hp0200/moonbit-sparse-math/issues/76) · 分支：`perf/real-matrix-benchmark`",
        "> 本报告由 `tools/render_performance_report.py` 从 `test_data/scipy_baseline.json` 与 `test_data/moonbit_baseline.json` 自动合并生成。",
        "",
    ]
    if scipy and moonbit:
        target = target_label(moonbit)
        ratios = compute_performance_ratios(scipy, moonbit)
        pcg_summary = primary_pcg_summary(scipy, moonbit)
        failures = validate_baselines(manifest, scipy, moonbit)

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

        sell_ratios: list[float] = []
        for entry in moonbit.get("matrices", []):
            sell = entry.get("sell_simd", {})
            spmv_time = entry.get("spmv", {}).get("time_ms")
            if sell.get("status") == "ok" and spmv_time:
                sell_ratios.append(sell["time_ms"] / spmv_time)
        if sell_ratios:
            sell_range = _ratio_range_text(sell_ratios, 2)
            if all(value > 1.0 for value in sell_ratios):
                simd_line = (
                    f"- SIMD：可运行矩阵上 `spmv_sell_simd` 比 CSR 标量慢 **{sell_range}**，"
                    "本组真实矩阵上没有观察到 SELL SIMD 收益。"
                )
            elif all(value < 1.0 for value in sell_ratios):
                simd_line = (
                    f"- SIMD：可运行矩阵上 `spmv_sell_simd` 耗时为 CSR 标量的 **{sell_range}**，"
                    "观察到了 SELL SIMD 收益。"
                )
            else:
                simd_line = (
                    f"- SIMD：`spmv_sell_simd` / CSR 标量耗时比为 **{sell_range}**，"
                    "收益随矩阵结构变化。"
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

    lines.extend(build_environment_section(scipy, moonbit))
    lines.extend(build_matrix_suite_section(manifest, scipy))
    lines.extend(build_correctness_section(manifest, scipy, moonbit))
    lines.extend(build_spmv_performance_section(manifest, scipy, moonbit))
    lines.extend(build_pcg_section(manifest, scipy, moonbit))
    lines.extend(build_rcm_section(manifest, scipy, moonbit))
    lines.extend(build_simd_section(manifest, scipy, moonbit))
    lines.extend(build_memory_section(manifest, scipy, moonbit))
    lines.extend(build_native_section())
    lines.extend(build_analysis_section(manifest, scipy, moonbit))
    lines.extend(build_repro_section(bool(scipy and moonbit)))
    return "\n".join(lines).rstrip() + "\n"


def main() -> int:
    args = parse_args()
    manifest = load_json_required(args.manifest.resolve())
    scipy = load_json_optional(args.scipy.resolve())
    moonbit = load_json_optional(args.moonbit.resolve())
    failures = validate_baselines(manifest, scipy, moonbit)
    if failures:
        print("baseline validation failed:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1

    report = build_report(manifest, scipy, moonbit)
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

    lines.extend(["", "**SIMD 收益衰减的矩阵与原因**：", ""])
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
        if stats_pool:
            mean_low = min(stats["mean"] for stats in stats_pool)
            mean_high = max(stats["mean"] for stats in stats_pool)
            lines.append(
                f"- SpMV 是低算术强度、访存受限的内核；本组矩阵平均每行仅 "
                f"{mean_low:.2f}–{mean_high:.2f} 个非零元，2-lane `f64x2` 循环迭代次数很少，"
                "向量化收益容易被块控制流、行重排/逆置换以及 `sorted_y` 与 `y` 两次输出写回抵消。"
            )
            low_cv = min(stats_pool, key=lambda stats: stats["cv"])
            high_cv = max(stats_pool, key=lambda stats: stats["cv"])
            low_cv_detail = next(
                (item for item in sell_details if item["stats"] is low_cv), None
            )
            high_cv_detail = next(
                (item for item in sell_details if item["stats"] is high_cv), None
            )
            if low_cv_detail and high_cv_detail:
                low_padding = (low_cv_detail.get("padding") or 0.0) * 100.0
                high_padding = (high_cv_detail.get("padding") or 0.0) * 100.0
                lines.append(
                    f"- `{low_cv_detail['id']}` 的 padding 比率为 {low_padding:.4f}%、"
                    f"行 nnz CV 仅 {low_cv['cv']:.2f}，但 SELL SIMD / CSR 为 "
                    f"{low_cv_detail['ratio']:.2f}x，说明主要开销来自 SELL 布局与额外写回，"
                    f"而非 padding 本身；`{high_cv_detail['id']}` 的行 nnz CV 为 "
                    f"{high_cv['cv']:.2f}、最长行 {high_cv['max']}、padding 比率 "
                    f"{high_padding:.4f}%，SELL SIMD / CSR 为 "
                    f"{high_cv_detail['ratio']:.2f}x，高行方差会进一步放大块内不均衡与离散访存开销。"
                )
        lines.append(
            "- 若未来要继续挖掘 SIMD，更值得尝试的是 CSR 原生向量化（无需行重排）、"
            "复用输出缓冲区、减少临时数组、在 Wasm SIMD128 上使用更宽的向量，以及对高方差行做负载均衡；"
            "单纯把 CSR 转成当前 SELL-C-2 布局无法在这类真实矩阵上带来收益。"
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
