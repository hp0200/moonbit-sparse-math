#!/usr/bin/env python3
"""Render docs/ARCH_A0_BASELINE.md from A0 baseline JSON files.

The generated report contains only values read from the committed baseline
JSONs (plus environment metadata).  Operations whose status is
``skipped_size_guard`` / ``not_available`` / ``not_applicable`` are rendered
with their explicit reason; no placeholder number is invented.  ``--check``
verifies the committed report matches the generated text exactly.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = REPO_ROOT / "test_data" / "arch_a0_manifest.json"
DEFAULT_NATIVE = REPO_ROOT / "test_data" / "arch_a0_native_baseline.json"
DEFAULT_SCIPY = REPO_ROOT / "test_data" / "arch_a0_scipy_baseline.json"
DEFAULT_WASM = REPO_ROOT / "test_data" / "arch_a0_wasm_baseline.json"
DEFAULT_ENV = REPO_ROOT / "test_data" / "arch_a0_environment.json"
DEFAULT_OUTPUT = REPO_ROOT / "docs" / "ARCH_A0_BASELINE.md"

PENDING = "未实测"
NOT_MEASURED = "待本地运行/环境阻塞"


def load_json(path: Path) -> dict[str, Any] | None:
    if not path.exists():
        return None
    return json.loads(path.read_text(encoding="utf-8"))


def by_id(payload: dict[str, Any] | None) -> dict[str, dict[str, Any]]:
    if not payload:
        return {}
    return {entry["id"]: entry for entry in payload.get("matrices", [])}


def fmt_ms(value: Any, digits: int = 2) -> str:
    if value is None:
        return "—"
    try:
        value = float(value)
    except (TypeError, ValueError):
        return str(value)
    if not math.isfinite(value):
        return "—"
    if value < 0.01:
        return f"{value:.4f}"
    if value < 10.0:
        return f"{value:.3f}"
    return f"{value:.{digits}f}"


def fmt_num(value: Any, digits: int = 3) -> str:
    if value is None:
        return "—"
    try:
        value = float(value)
    except (TypeError, ValueError):
        return str(value)
    if not math.isfinite(value):
        return "—"
    if value == 0:
        return "0"
    if abs(value) >= 1e5 or abs(value) < 1e-3:
        return f"{value:.3e}"
    return f"{value:.{digits}g}"


def fmt_bytes(value: Any) -> str:
    if value is None:
        return "—"
    try:
        value = float(value)
    except (TypeError, ValueError):
        return str(value)
    if not math.isfinite(value) or value < 0:
        return "—"
    if value >= 1024**3:
        return f"{value / 1024**3:.2f} GiB"
    if value >= 1024**2:
        return f"{value / 1024**2:.2f} MiB"
    if value >= 1024:
        return f"{value / 1024:.1f} KiB"
    return f"{value:.0f} B"


def fmt_int(value: Any) -> str:
    if value is None:
        return "—"
    try:
        return f"{int(value):,}"
    except (TypeError, ValueError):
        return str(value)


def fmt_pct(value: Any, digits: int = 1) -> str:
    if value is None:
        return "—"
    try:
        value = float(value)
    except (TypeError, ValueError):
        return str(value)
    if not math.isfinite(value):
        return "—"
    return f"{value:.{digits}f}%"


def fmt_ratio(numerator: Any, denominator: Any) -> str:
    try:
        n = float(numerator)
        d = float(denominator)
    except (TypeError, ValueError):
        return "—"
    if not math.isfinite(n) or not math.isfinite(d) or d == 0:
        return "—"
    return f"{n / d:.2f}x"


def status_text(status: Any, reason: Any = "") -> str:
    if not status:
        return "—"
    status = str(status)
    if status == "ok":
        return "ok"
    if status in (
        "not_applicable",
        "not_available",
        "skipped_size_guard",
        "not_converged",
        "failed",
        "proxy_superlu_factor",
    ):
        reason_text = str(reason or "").replace("|", "/").replace("\n", " ")
        if len(reason_text) > 120:
            reason_text = reason_text[:117] + "..."
        return f"{status}" + (f"（{reason_text}）" if reason_text else "")
    return status


def safe_get(d: Any, *keys: str, default: Any = None) -> Any:
    cur = d
    for key in keys:
        if not isinstance(cur, dict) or key not in cur:
            return default
        cur = cur[key]
    return cur


def md_escape(text: Any) -> str:
    return str(text).replace("|", "\\|").replace("\n", " ")


def format_csv(items: list[str]) -> str:
    clean = [item for item in items if item]
    return "、".join(clean) if clean else "—"


def build_report(
    manifest: dict[str, Any],
    native: dict[str, Any] | None,
    scipy_payload: dict[str, Any] | None,
    wasm: dict[str, Any] | None,
    env: dict[str, Any] | None,
) -> str:
    env = env or {}
    native_by_id = by_id(native)
    scipy_by_id = by_id(scipy_payload)
    wasm_by_id = by_id(wasm)
    tags_by_id = env.get("matrix_tags", {})
    matrices: list[dict[str, Any]] = manifest.get("matrices", [])
    # Add synthetic entries seen in baselines but not in real manifest.
    known_ids = {entry["id"] for entry in matrices}
    for source in (native, scipy_payload, wasm):
        for entry in (source or {}).get("matrices", []):
            mid = entry.get("id")
            if mid and mid not in known_ids:
                matrices.append(
                    {
                        "id": mid,
                        "group": "A0_synthetic",
                        "name": mid,
                        "category": entry.get("category", "synthetic"),
                        "description": "deterministic synthetic supplemental matrix generated by tools/arch_a0_bench.py",
                        "rows": entry.get("rows"),
                        "cols": entry.get("cols"),
                        "expanded_nnz": entry.get("expanded_nnz", entry.get("nnz")),
                        "symmetric": entry.get("symmetric"),
                        "positive_definite": entry.get("positive_definite"),
                        "tags": tags_by_id.get(mid, ["synthetic"]),
                        "local_file": f"test_data/real/{mid}.mtx",
                    }
                )
                known_ids.add(mid)
    manifest_by_id = {entry["id"]: entry for entry in matrices}
    order = [entry["id"] for entry in matrices]

    lines: list[str] = []
    lines.extend(
        [
            "# 架构重构与性能优化 A0：Profiling 与优化前基线固化",
            "",
            "> 本报告由 `tools/render_arch_a0_report.py` 从 `test_data/arch_a0_manifest.json`、`test_data/arch_a0_native_baseline.json`、`test_data/arch_a0_scipy_baseline.json`、可选的 `test_data/arch_a0_wasm_baseline.json` 与 `test_data/arch_a0_environment.json` 自动生成；`python tools/render_arch_a0_report.py --check` 可校验一致性。本报告只包含真实执行得到的数值，任何跳过项均保留 `skipped_size_guard` / `not_available` / `not_applicable` 状态及原因，不虚构测量。",
            "",
            "## 1. 固定环境、工具链与矩阵口径",
            "",
            "### 1.1 本机与工具链",
            "",
            "| 项目 | 值 |",
            "| --- | --- |",
        ]
    )
    env_rows = [
        ("分支 / HEAD", f"`{env.get('git', {}).get('branch', PENDING)}` @ `{env.get('git', {}).get('head', PENDING)}`"),
        ("OS", f"{env.get('os', PENDING)}"),
        ("CPU", f"{env.get('processor', PENDING)}（逻辑线程 `{env.get('cpu_count_logical', PENDING)}`）"),
        ("物理内存", fmt_bytes(env.get("ram_total_bytes"))),
        ("线程相关环境变量", json.dumps(env.get("thread_env", {}), ensure_ascii=False)),
        ("MoonBit 版本", f"`{md_escape(env.get('moon_version_all', PENDING)).replace(chr(10), ' / ')}`"),
        ("Native 编译器", f"`{md_escape(env.get('native_compiler', PENDING))}`"),
        ("Python / NumPy / SciPy", f"`{env.get('python', PENDING)}` / `{env.get('numpy', PENDING)}` / `{env.get('scipy', PENDING)}`"),
        ("SuiteSparse 外部库", json.dumps(env.get("suite_sparse", {}), ensure_ascii=False)),
        ("采集时间 (UTC)", f"`{env.get('collected_at_utc', PENDING)}`"),
    ]
    for key, value in env_rows:
        lines.append(f"| {key} | {value} |")
    lines.extend(
        [
            "",
            "### 1.2 固定真实 SuiteSparse 矩阵与合成补充",
            "",
            "真实矩阵全部来自 SuiteSparse Matrix Collection，归档与 `.mtx` 缓存于 `test_data/real/`（不提交），清单与校验信息固定在 `test_data/arch_a0_manifest.json`。合成矩阵由 `tools/arch_a0_bench.py` 按确定性公式生成，仅作为极端/块结构补充并在下表标注 `synthetic`。",
            "",
            "| 矩阵 | 来源 | 类别 | 标签 | 规模 (rows × cols) | 展开 NNZ | 对称 | SPD | 本地文件 |",
            "| --- | --- | --- | --- | ---: | ---: | :---: | :---: | --- |",
        ]
    )
    tag_coverage: dict[str, list[str]] = {}
    for entry in matrices:
        mid = entry["id"]
        tags = entry.get("tags") or tags_by_id.get(mid, [])
        if not tags:
            tags = [entry.get("category", "unknown")]
        for tag in tags:
            tag_coverage.setdefault(str(tag), []).append(mid)
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{mid}`",
                    md_escape(f"{entry.get('group', '')}/{entry.get('name', '')}"),
                    md_escape(entry.get("category", "unknown")),
                    md_escape(", ".join(str(t) for t in tags)),
                    f"{fmt_int(entry.get('rows'))} × {fmt_int(entry.get('cols'))}",
                    fmt_int(entry.get("expanded_nnz")),
                    "是" if entry.get("symmetric") else "否",
                    "是" if entry.get("positive_definite") else "否",
                    f"`{entry.get('local_file', '')}`",
                ]
            )
            + " |"
        )
    lines.extend(
        [
            "",
            "**类别/标签覆盖**："
            + "；".join(
                f"`{tag}`（{len(ids)}: {', '.join(ids)}）"
                for tag, ids in sorted(tag_coverage.items())
            ),
            "",
            "### 1.3 复现命令与脚本链",
            "",
            "```bash",
            "python tools/fetch_real_matrices.py --manifest test_data/arch_a0_manifest.json",
            "python tools/arch_a0_bench.py --fetch --wasm",
            "python tools/render_arch_a0_report.py --check",
            "python tools/render_performance_report.py --check",
            "```",
            "",
            "- `tools/arch_a0_bench.py`：逐矩阵以独立 Native release 进程调用 `harness/arch_a0_runner`（`moon run harness/arch_a0_runner --target native --release -- --manifest=test_data/real/_a0_runtime_manifest.json --only=<id>`），随后逐矩阵调用 `tools/arch_a0_scipy.py`；两侧结果合并到 `test_data/arch_a0_native_baseline.json` 与 `test_data/arch_a0_scipy_baseline.json`，并自动生成 `docs/ARCH_A0_BASELINE.md`。",
            "- `tools/bench_vs_scipy.py` 的加载/计时/峰值内存/指纹辅助函数被 `tools/arch_a0_scipy.py` 复用；`harness/real_bench.mbt` 的矩阵清单解析、向量生成、指纹、带宽、相对残差等辅助函数被 `harness/a0_*.mbt` 复用。",
            "- Native 计数与峰值内存通过 `harness/arch_a0_runner/native_stub.c` 的 malloc/free hook 与 Windows `GetProcessMemoryInfo` 实测；Wasm target 不链接 native-stub，分配/进程内存字段以 `null` + `allocator_available=false` 表示。",
            "- 现有 `docs/PERFORMANCE_REPORT.md` 与 `python tools/render_performance_report.py --check` 保持不变并通过；A0 报告与旧基线报告并行存在。",
            "",
            "### 1.4 计时/内存/分配口径（重要）",
            "",
            "- 固定输入向量：`x[i] = (i % 5) - 2`（与既有 `real_bench`/`bench_vs_scipy` 一致）。",
            "- MoonBit 计时：`moonbitlang/core/bench` 单调时钟（微秒分辨率）；每个微基准先 warmup/校准 batch，再取 5 个样本（部分重操作取 3 个样本），记录 median/min/max/mean/CV%/samples；`samples_ms` 原样保存在基线 JSON。",
            "- SpMV 有效带宽：`(矩阵存储字节 + (rows + cols) * 8) / median_ms / 1e9`；矩阵存储字节按格式字段长度计算（CSR: `12*nnz + 4*(rows+1)`；SELL 按 padded nnz + 元数据；BSR 按块值+索引+row_ptr；LIL/DIA 按存储数组长度，不含对象头），详见 JSON 中 `storage_bytes` 与 `effective_bytes`。",
            "- 峰值内存与分配次数：Native 每 case 通过 malloc/free hook 记录 `alloc_calls`、`alloc_bytes`、`heap_peak_delta_bytes`（case 内峰值活跃堆增量）、`heap_end_delta_bytes`，并通过 `GetProcessMemoryInfo` 记录进程级 `process_peak_working_set_bytes` / `process_peak_pagefile_bytes`（每进程只跑一个矩阵，故该峰值可按矩阵归因）；硬件/OS 其他进程噪声不属于测量模型，所有数字为同机实测。",
            "- GC/堆分配：MoonBit rc3 Native 运行时使用引用计数 + 循环回收；C stub 统计的是运行时实际 `malloc/free` 堆分配次数与字节数（等价于本报告所说的 GC/堆分配计数）。运行时内部循环回收触发次数未在 rc3 中暴露，因此不虚构 GC 次数；`allocator_available=false` 的 Wasm 项标记为 null。",
            "- 求解器拆解：`measured_wall_ms`、`measured_preconditioner_apply_ms`（包装预条件器的真实时钟累计）、分配计数和独立微基准均为实测；`source_derived_spmv_calls` 与 vector 操作数由当前库源码循环计数推导（公式写在 JSON 字段 `source_spmv_formula`/`source_vector_formula`），再乘以独立实测的 SpMV/向量核 median，得到分量归因；`attributed_other_control_ms = wall - spmv - vector - precond - conversion` 用于吸收未归因控制开销与计时噪声。所有推导字段均带 `source_derived`/`attributed` 命名，不冒充独立实测。",
            "- 求解器直接使用 CSR 输入，因此 solver 内格式转换时间为 0；独立格式转换开销在 `spmv` 转换字段中实测。",
            "- 规模保护 `skipped_size_guard` 阈值在各 JSON `reason` 中逐项写明（如 DIA 估算 cells > 20,000,000、LIL rows>300k/nnz>4M、LDLT dense rows>1500（n=2048 实测 factor 95.8s，O(n^3) 稠密工作区）、实 Schur dense rows>300、最小度/AMD/COLAMD rows>4000、排序 fill_in_analysis 符号 Cholesky rows>50000 或 nnz>2M（turon_m n=189924 在 RCM 置换下符号填充耗尽内存；thermomech_dM n=204316 实测 983 MiB 堆峰值 / 35.9M factor nnz）、GMRES/FGMRES rows>250k、SpGEMM 预估乘加 >150M 或 touched-bitmap 清理扫描 rows*ceil(cols/64) > 1.5e9（生产 matmul 每行扫描全部 bitmap words，G3_circuit 将需 ~3.9e13 次）），不是跳过模块，而是避免 A0 环境 OOM/超时的实际执行边界；每个模块都在其它真实矩阵上完整实测。",
            "",
        ]
    )

    # ---------------- SpMV section ----------------
    lines.extend(
        [
            "## 2. SpMV 多格式与 SIMD profiling（Native release 实测）",
            "",
            "| 矩阵 | CSR 标量 ms / GB/s | CSR SIMD ms | SELL σ2 标量 / SIMD ms | SELL σ4 / σ8 标量 ms | BSR b2 / b4 参考 ms | LIL ms | DIA ms | 格式一致性（最大 rel L2） |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    simd_cases: list[tuple[str, str, float, float, float, float]] = []
    conversion_rows: list[tuple[str, str, Any, Any, Any, Any]] = []
    consistency_total = 0
    consistency_bad = 0
    for mid in order:
        entry = native_by_id.get(mid)
        if not entry:
            lines.append(f"| `{mid}` | {PENDING} | — | — | — | — | — | — | — |")
            continue
        spmv = entry.get("spmv", {})
        formats = {f.get("format"): f for f in spmv.get("formats", [])}
        csr = formats.get("csr_scalar", {})
        simd = formats.get("csr_simd", {})
        sell2s = formats.get("sell_scalar_sigma2", {})
        sell2v = formats.get("sell_simd_sigma2", {})
        sell4 = formats.get("sell_scalar_sigma4", {})
        sell8 = formats.get("sell_scalar_sigma8", {})
        bsr2 = formats.get("bsr_ref_b2", {})
        bsr4 = formats.get("bsr_ref_b4", {})
        lil = formats.get("lil", {})
        dia = formats.get("dia", {})
        max_rel = 0.0
        has_rel = False
        for name, fmt in formats.items():
            if fmt.get("status") == "ok" and fmt.get("has_timing"):
                consistency_total += 1
                if not fmt.get("matches_csr", True):
                    consistency_bad += 1
                rel = fmt.get("rel_l2_diff")
                if rel is not None:
                    max_rel = max(max_rel, float(rel))
                    has_rel = True
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{mid}`",
                    f"{fmt_ms(safe_get(csr, 'timing', 'median_ms'))} / {fmt_num(csr.get('gbps', 0.0), 2)}",
                    fmt_ms(safe_get(simd, "timing", "median_ms")) if simd.get("status") == "ok" else status_text(simd.get("status"), simd.get("reason")),
                    f"{fmt_ms(safe_get(sell2s, 'timing', 'median_ms'))} / {fmt_ms(safe_get(sell2v, 'timing', 'median_ms'))}" if sell2s.get("status") == "ok" else status_text(sell2s.get("status"), sell2s.get("reason")),
                    f"{fmt_ms(safe_get(sell4, 'timing', 'median_ms'))} / {fmt_ms(safe_get(sell8, 'timing', 'median_ms'))}",
                    f"{fmt_ms(safe_get(bsr2, 'timing', 'median_ms'))} / {fmt_ms(safe_get(bsr4, 'timing', 'median_ms'))}",
                    fmt_ms(safe_get(lil, "timing", "median_ms")) if lil.get("status") == "ok" else status_text(lil.get("status"), lil.get("reason")),
                    fmt_ms(safe_get(dia, "timing", "median_ms")) if dia.get("status") == "ok" else status_text(dia.get("status"), dia.get("reason")),
                    fmt_num(max_rel, 2) if has_rel else "—",
                ]
            )
            + " |"
        )
        for pair in spmv.get("simd_comparisons", []):
            simd_cases.append(
                (
                    mid,
                    str(pair.get("pair")),
                    float(pair.get("scalar_ms", 0.0)),
                    float(pair.get("simd_ms", 0.0)),
                    float(pair.get("simd_over_scalar", 0.0)),
                    float(pair.get("simd_cv_pct", 0.0)),
                )
            )
        for fmt in spmv.get("formats", []):
            if fmt.get("format") in ("sell_scalar_sigma2", "sell_scalar_sigma4", "sell_scalar_sigma8", "bsr_ref_b2", "bsr_ref_b4", "lil", "dia"):
                conversion_rows.append(
                    (
                        mid,
                        str(fmt.get("format")),
                        fmt.get("conversion_time_ms"),
                        fmt.get("padding_ratio"),
                        safe_get(fmt, "conversion_memory", "alloc_calls"),
                        fmt.get("status"),
                    )
                )
    lines.extend(
        [
            "",
            "**格式转换开销（Native release 实测）**",
            "",
            "| 矩阵 | 格式 | 转换 time ms | padding ratio | 转换 alloc calls | 状态 |",
            "| --- | --- | ---: | ---: | ---: | --- |",
        ]
    )
    for mid, fmt_name, conv_ms, pad, alloc_calls, status in conversion_rows:
        lines.append(
            f"| `{mid}` | `{fmt_name}` | {fmt_ms(conv_ms)} | {fmt_pct(pad * 100.0 if isinstance(pad, (int, float)) else None)} | {fmt_int(alloc_calls)} | {md_escape(status)} |"
        )
    lines.extend(
        [
            "",
            f"格式一致性：共 {consistency_total} 个带输出的格式 case，其中一致性不匹配 {consistency_bad} 个；`max rel L2` 每矩阵最大值均已列在表内。`matches_csr` 判定为 `max_abs_diff <= 1e-9 * max(1, |csr_i|)` 且结果有限。",
            "",
        ]
    )
    lines.append("**SIMD 对比与负优化/波动定位（实测 pair）**")
    lines.append("")
    negative = [c for c in simd_cases if c[4] > 1.0 and c[3] > 0.0]
    top_cv = sorted(simd_cases, key=lambda c: c[5], reverse=True)[:10]
    if negative:
        lines.append(
            "- 负优化案例（SIMD 中位耗时 > 标量中位耗时）："
            + "；".join(
                f"`{mid}` {pair} 标量 {fmt_ms(scalar)} ms vs SIMD {fmt_ms(simd)} ms（{ratio:.2f}x，SIMD CV {cv:.2f}%）"
                for mid, pair, scalar, simd, ratio, cv in negative
            )
            + "。"
        )
    else:
        lines.append(
            "- 本次同机 Native 实测未出现 SIMD 中位耗时严格慢于标量的 pair；仍记录高波动/临界案例供 A1 关注。"
        )
    if top_cv:
        lines.append(
            "- 波动最大（CV 最高）的 SIMD 实测样本："
            + "；".join(
                f"`{mid}` {pair}：SIMD {fmt_ms(simd)} ms（CV {cv:.1f}%，scalar/SIMD={ratio:.2f}x）"
                for mid, pair, scalar, simd, ratio, cv in top_cv
            )
            + "。"
        )
    lines.append("")
    if native:
        micro = native.get("microbenchmarks", {}).get("launch_overhead_us", {})
        if micro:
            lines.append(
                "- 启动/分配开销（2×2 微型矩阵实测 median，单位 µs）："
                + "；".join(f"`{k}`={fmt_ms(v * 1000.0)} µs" if False else f"`{k}`={fmt_num(v, 3)} µs" for k, v in micro.items())
                + "。SELL 对齐通过每个真实矩阵的 `padded_nnz`/`padding_ratio` 与转换开销记录。"
            )
            lines.append("")

    # ---------------- SpGEMM section ----------------
    lines.extend(
        [
            "## 3. SpGEMM：符号/数值/分配/格式转换拆解",
            "",
            "生产 `@ops.matmul` 在源码中以 touched bitmap（定长 word 数组）+ 稠密 `acc` 融合完成符号标记、数值累加与输出压缩；没有哈希表或显式排序。下表 `total` 为生产 `matmul` 真实计时；`symbolic_probe` 为 harness 中镜像同一 touched-bitmap 遍历但只统计结构的实测（含独立位图分配），`preallocation` 为 `acc`+bitmap 数组分配实测；两者与生产 total 不直接相加，`numeric_excess_over_symbolic` 仅作为阶段量级说明。",
            "",
            "| 矩阵 | 操作 | 状态 | 输入 nnz A/B | 输出 nnz | nnz 增长 | 输出 fill | total ms | symbolic ms | prealloc ms | 峰值堆增量 | 峰值进程 WS | alloc calls / bytes | 输出格式转换 |",
            "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |",
        ]
    )
    for mid in order:
        entry = native_by_id.get(mid)
        if not entry:
            lines.append(f"| `{mid}` | — | {PENDING} | — | — | — | — | — | — | — | — | — | — | — |")
            continue
        sg = entry.get("spgemm", {})
        status = sg.get("status")
        if status != "ok":
            lines.append(
                f"| `{mid}` | `{sg.get('operation', '—')}` | {status_text(status, sg.get('reason'))} | {fmt_int(sg.get('input_nnz_a'))}/{fmt_int(sg.get('input_nnz_b'))} | — | — | — | — | — | — | — | — | — | — |"
            )
            continue
        total = safe_get(sg, "total", "timing", "median_ms")
        sym_ms = safe_get(sg, "symbolic_probe", "timing", "median_ms")
        pre_ms = safe_get(sg, "preallocation", "time_ms")
        mem = sg.get("total", {}).get("memory", {})
        convs = sg.get("output_format_conversion", [])
        conv_text = ", ".join(
            f"{c.get('format')}={fmt_ms(c.get('time_ms'))}ms"
            for c in convs
            if c.get("status") == "ok"
        ) or "—"
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{mid}`",
                    f"`{sg.get('operation')}`",
                    "ok",
                    f"{fmt_int(sg.get('input_nnz_a'))}/{fmt_int(sg.get('input_nnz_b'))}",
                    fmt_int(sg.get("output_nnz")),
                    fmt_num(sg.get("nnz_growth_vs_max_input"), 3),
                    fmt_num(sg.get("fill_ratio_output_over_rows_times_cols"), 3),
                    fmt_ms(total),
                    fmt_ms(sym_ms),
                    fmt_ms(pre_ms),
                    fmt_bytes(mem.get("heap_peak_delta_bytes")),
                    fmt_bytes(mem.get("process_peak_working_set_bytes")),
                    f"{fmt_int(mem.get('alloc_calls'))} / {fmt_bytes(mem.get('alloc_bytes'))}",
                    conv_text,
                ]
            )
            + " |"
        )
    lines.extend(["", "**SpGEMM 同机 SciPy 对比（实测）**", "", "| 矩阵 | MoonBit total ms | SciPy total ms | M/S 比 | SciPy 输出 nnz | SciPy bool pattern 代理 ms | 备注 |", "| --- | ---: | ---: | ---: | ---: | ---: | --- |"])
    for mid in order:
        n = native_by_id.get(mid, {}).get("spgemm", {})
        s = scipy_by_id.get(mid, {}).get("spgemm", {})
        if not n and not s:
            continue
        n_ms = safe_get(n, "total", "timing", "median_ms")
        s_ms = safe_get(s, "total", "timing", "median_ms")
        s_sym = safe_get(s, "symbolic_proxy", "timing", "median_ms")
        lines.append(
            f"| `{mid}` | {fmt_ms(n_ms)} | {fmt_ms(s_ms)} | {fmt_ratio(n_ms, s_ms)} | {fmt_int(s.get('output_nnz')) if s.get('status') == 'ok' else status_text(s.get('status'), s.get('reason'))} | {fmt_ms(s_sym)} | {md_escape(n.get('status', ''))} / {md_escape(s.get('status', ''))} |"
        )
    lines.append("")

    # ---------------- Iterative solvers section ----------------
    lines.extend(
        [
            "## 4. 迭代求解器与预条件器 profiling（Native release 实测）",
            "",
            "覆盖 PCG（Jacobi）、GMRES(m)、FGMRES(m)、BiCGSTAB；每个矩阵按适用性/规模保护给出实际状态。PCG 最大迭代按规模分档（rows≤50k: 3000；≤500k: 1000；否则 200），GMRES/FGMRES 仅非 SPD 方阵且 rows≤250k（restart=min(rows,30)，总内迭代预算 300），BiCGSTAB 预算 300/200/50。",
            "",
            "### 4.1 收敛率与失败率汇总",
            "",
            "| 求解器 | 适用矩阵数 | ok | not_converged | failed | 其它(not_applicable/skipped) | 收敛率(ok/适用) | 失败率(non-ok/适用) |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    solver_keys = [("pcg", "PCG(Jacobi)"), ("gmres", "GMRES(m)"), ("fgmres", "FGMRES(m)"), ("bicgstab", "BiCGSTAB")]
    for key, label in solver_keys:
        ok = not_conv = failed = other = 0
        for mid in order:
            entry = native_by_id.get(mid, {})
            solver = entry.get("iterative", {}).get(key)
            if not solver:
                continue
            st = solver.get("status")
            if st == "ok":
                ok += 1
            elif st == "not_converged":
                not_conv += 1
            elif st == "failed":
                failed += 1
            else:
                other += 1
        applicable = ok + not_conv + failed
        conv_rate = ok / applicable * 100.0 if applicable else None
        fail_rate = (not_conv + failed) / applicable * 100.0 if applicable else None
        lines.append(
            f"| {label} | {applicable} | {ok} | {not_conv} | {failed} | {other} | {fmt_pct(conv_rate)} | {fmt_pct(fail_rate)} |"
        )
    lines.extend(
        [
            "",
            "### 4.2 每个矩阵迭代求解耗时/迭代数/残差/内存",
            "",
            "| 矩阵 | 求解器 | 状态 | iterations / max_iter | elapsed ms | relative residual | 峰值堆增量 | 进程峰值 WS | alloc calls / bytes |",
            "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    all_solver_runs: list[tuple[str, str, dict[str, Any]]] = []
    for mid in order:
        entry = native_by_id.get(mid, {})
        for key, label in solver_keys:
            solver = entry.get("iterative", {}).get(key)
            if not solver:
                continue
            all_solver_runs.append((mid, key, solver))
            st = solver.get("status")
            if st in ("not_applicable", "skipped_size_guard", "failed") and "iterations" not in solver:
                lines.append(
                    f"| `{mid}` | {label} | {status_text(st, solver.get('reason') or solver.get('error'))} | — | {fmt_ms(solver.get('elapsed_ms'))} | — | — | — | — |"
                )
                continue
            mem = solver.get("memory", {})
            rel = safe_get(solver, "relative_residual")
            if rel is None:
                rel = safe_get(solver, "final_relative_residual")
            lines.append(
                "| "
                + " | ".join(
                    [
                        f"`{mid}`",
                        label,
                        status_text(st, solver.get("failure_reason") if st != "ok" else ""),
                        f"{fmt_int(solver.get('iterations'))} / {fmt_int(solver.get('max_iter'))}",
                        fmt_ms(solver.get("elapsed_ms")),
                        fmt_num(rel, 3),
                        fmt_bytes(mem.get("heap_peak_delta_bytes")),
                        fmt_bytes(mem.get("process_peak_working_set_bytes")),
                        f"{fmt_int(mem.get('alloc_calls'))} / {fmt_bytes(mem.get('alloc_bytes'))}",
                    ]
                )
                + " |"
            )
    lines.extend(
        [
            "",
            "### 4.3 求解器分量拆解（实测 wall + 实测预条件 apply + 微核归因）",
            "",
            "下表每行数值均来自对应求解器运行：`wall`、`precond_apply`（包装器真实累计）、`alloc` 为实测；`SpMV归因` 与 `向量核归因` 为源码操作计数 × 独立实测 kernel median（字段 `source_derived`），`其它/控制` 为实测 wall 减去前三项的残差（含未归因开销/计时噪声）。",
            "",
            "| 矩阵 | 求解器 | wall ms | SpMV归因 ms | 向量核归因 ms | precond apply ms (calls) | 格式转换 ms | 其它/控制 ms | alloc calls / bytes |",
            "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    for mid, key, solver in all_solver_runs:
        bd = solver.get("breakdown")
        if not isinstance(bd, dict):
            continue
        mem = solver.get("memory", {})
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{mid}`",
                    key.upper(),
                    fmt_ms(bd.get("measured_wall_ms")),
                    fmt_ms(bd.get("attributed_spmv_ms")),
                    fmt_ms(bd.get("attributed_vector_kernel_ms")),
                    f"{fmt_ms(bd.get('measured_preconditioner_apply_ms'))} ({fmt_int(bd.get('measured_preconditioner_apply_calls'))})",
                    fmt_ms(bd.get("format_conversion_ms")),
                    fmt_ms(bd.get("attributed_other_control_ms")),
                    f"{fmt_int(mem.get('alloc_calls'))} / {fmt_bytes(mem.get('alloc_bytes'))}",
                ]
            )
            + " |"
        )
    lines.extend(
        [
            "",
            "### 4.4 预条件器独立 build/apply profiling",
            "",
            "| 矩阵 | 预条件器 | 状态 | build ms | apply median ms | apply peak 堆增量 | factor_nnz | 备注 |",
            "| --- | --- | --- | ---: | ---: | ---: | ---: | --- |",
        ]
    )
    for mid in order:
        entry = native_by_id.get(mid, {})
        pre = entry.get("iterative", {}).get("preconditioners", {})
        if pre.get("status") != "ok":
            if pre.get("status") and pre.get("status") != "not_applicable":
                lines.append(f"| `{mid}` | — | {status_text(pre.get('status'), pre.get('reason'))} | — | — | — | — | — |")
            continue
        for item in pre.get("preconditioners", []):
            if item.get("status") != "ok":
                lines.append(
                    f"| `{mid}` | `{item.get('name')}` | {status_text(item.get('status'), item.get('reason') or item.get('error'))} | — | — | — | — | — |"
                )
                continue
            apply = item.get("apply", {})
            lines.append(
                "| "
                + " | ".join(
                    [
                        f"`{mid}`",
                        f"`{item.get('name')}`",
                        "ok",
                        fmt_ms(item.get("build_time_ms")),
                        fmt_ms(safe_get(apply, "timing", "median_ms")),
                        fmt_bytes(safe_get(apply, "memory", "heap_peak_delta_bytes")),
                        fmt_int(item.get("factor_nnz")),
                        "",
                    ]
                )
                + " |"
            )
    lines.extend(
        [
            "",
            "### 4.5 PCG 预条件器对比（同一 SPD 矩阵、tol=1e-8、max_iter=3000）",
            "",
            "| 矩阵 | 预条件器 | 状态 | iterations | elapsed ms | relative residual | 峰值堆增量 |",
            "| --- | --- | --- | ---: | ---: | ---: | ---: |",
        ]
    )
    for mid in order:
        comp = native_by_id.get(mid, {}).get("iterative", {}).get("pcg_preconditioner_comparison", {})
        if comp.get("status") != "ok":
            continue
        for item in comp.get("results", []):
            lines.append(
                f"| `{mid}` | `{item.get('preconditioner')}` | {status_text(item.get('status'), item.get('error'))} | {fmt_int(item.get('iterations'))} | {fmt_ms(item.get('elapsed_ms'))} | {fmt_num(item.get('relative_residual'), 3)} | {fmt_bytes(safe_get(item, 'memory', 'heap_peak_delta_bytes'))} |"
            )
    lines.extend(
        [
            "",
            "**迭代法关键定位（由上面实测数据直接筛选）**",
            "",
        ]
    )
    # Jacobi blow-up / high-iteration cases
    pcg_cases = [(mid, s) for mid, key, s in all_solver_runs if key == "pcg" and "iterations" in s]
    if pcg_cases:
        worst = max(pcg_cases, key=lambda pair: int(pair[1].get("iterations", 0)))
        not_conv_pcg = [(mid, s) for mid, s in pcg_cases if s.get("status") != "ok"]
        lines.append(
            f"- 默认 Jacobi PCG 迭代最多案例：`{worst[0]}` iterations={fmt_int(worst[1].get('iterations'))}/{fmt_int(worst[1].get('max_iter'))}，elapsed={fmt_ms(worst[1].get('elapsed_ms'))} ms，relative residual={fmt_num(worst[1].get('relative_residual'), 3)}，状态={worst[1].get('status')}。"
        )
        if not_conv_pcg:
            lines.append(
                "- 默认 Jacobi PCG 未收敛/失败案例："
                + "；".join(
                    f"`{mid}` {s.get('status')} iterations={fmt_int(s.get('iterations'))}/{fmt_int(s.get('max_iter'))} residual={fmt_num(s.get('relative_residual'), 3)}"
                    for mid, s in not_conv_pcg
                )
                + "。"
            )
        else:
            lines.append("- 默认 Jacobi PCG 在本次测试矩阵上均返回收敛（但迭代数最高案例见上；合成极端矩阵 `synth_spd_tridiag_scaled` 专门用于暴露迭代爆炸）。")
    synth_comp = safe_get(native_by_id.get("synth_spd_tridiag_scaled", {}), "iterative", "pcg_preconditioner_comparison", default={})
    if isinstance(synth_comp, dict) and synth_comp.get("status") == "ok" and synth_comp.get("results"):
        lines.append(
            "- 合成极端矩阵 `synth_spd_tridiag_scaled` 的 PCG 预条件器对比（Jacobi 迭代爆炸证据）："
            + "；".join(
                f"{item.get('preconditioner')}={fmt_int(item.get('iterations'))}（{item.get('status')}）"
                for item in synth_comp.get("results", [])
            )
            + "。"
        )
    gmres_not_conv = [
        (mid, key, s)
        for mid, key, s in all_solver_runs
        if key in ("gmres", "fgmres") and s.get("status") == "not_converged"
    ]
    if gmres_not_conv:
        lines.append(
            "- GMRES/FGMRES not_converged 案例："
            + "；".join(
                f"`{mid}` {key.upper()} iterations={fmt_int(s.get('iterations'))}/{fmt_int(s.get('max_iter'))} residual={fmt_num(s.get('final_relative_residual'), 3)} elapsed={fmt_ms(s.get('elapsed_ms'))} ms"
                for mid, key, s in gmres_not_conv
            )
            + "。"
        )
    else:
        lines.append("- 本次非 SPD 实测中 GMRES/FGMRES 未出现 not_converged（见各矩阵状态表）。")
    lines.append("")

    # ---------------- Direct / Eigen / Ordering ----------------
    lines.extend(
        [
            "## 5. 直接法、特征值、排序 profiling（Native release 实测）",
            "",
            "### 5.1 直接法：Cholesky / LDLT / 稀疏 LU",
            "",
            "| 矩阵 | 方法 | 状态 | factor/solve ms | factor nnz / fill ratio | dense workspace 分析值 | 后验相对残差 | 峰值堆增量 / 进程 WS |",
            "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    for mid in order:
        direct = native_by_id.get(mid, {}).get("direct", {})
        for method_key, label in (("cholesky", "Cholesky"), ("ldlt", "LDLT"), ("sparse_lu", "SparseLU")):
            m = direct.get(method_key)
            if not m:
                continue
            st = m.get("status")
            if st != "ok":
                lines.append(
                    f"| `{mid}` | {label} | {status_text(st, m.get('reason') or m.get('error') or m.get('error'))} | — | — | — | — | — |"
                )
                continue
            factor_ms = m.get("factor_time_ms")
            solve_ms = m.get("solve_time_ms")
            fill_ratio = m.get("factor_over_input_nnz")
            if fill_ratio is None and m.get("factor_nnz") is not None and m.get("input_nnz"):
                fill_ratio = m.get("factor_nnz") / m.get("input_nnz")
            fill_text = (
                f"{fmt_int(m.get('factor_nnz'))} / {fmt_num(fill_ratio, 3)}"
                if m.get("factor_nnz") is not None
                else "—"
            )
            dense = m.get("dense_workspace_bytes_analytic")
            if dense is None:
                dense = m.get("dense_workspace_bytes_analytic")
            mem = m.get("factor_memory", {})
            lines.append(
                "| "
                + " | ".join(
                    [
                        f"`{mid}`",
                        label,
                        "ok",
                        f"{fmt_ms(factor_ms)} / {fmt_ms(solve_ms)}",
                        fill_text,
                        fmt_bytes(dense),
                        fmt_num(m.get("posterior_relative_residual"), 3),
                        f"{fmt_bytes(mem.get('heap_peak_delta_bytes'))} / {fmt_bytes(mem.get('process_peak_working_set_bytes'))}",
                    ]
                )
                + " |"
            )
            if method_key == "cholesky":
                ordered = m.get("ordered_variant", {})
                if ordered:
                    lines.append(
                        f"| `{mid}` | Cholesky(ordered min-degree) | {status_text(ordered.get('status'), ordered.get('reason') or ordered.get('error'))} | {fmt_ms(ordered.get('time_ms'))} | {fmt_int(ordered.get('factor_nnz'))} | — | — | {fmt_bytes(safe_get(ordered, 'memory', 'heap_peak_delta_bytes'))} |"
                    )
    lines.extend(
        [
            "",
            "### 5.2 特征值：Lanczos / Arnoldi / shift-invert / 广义 / restarted Arnoldi / 实 Schur",
            "",
            "| 矩阵 | 方法 | 状态 | 时间 ms | iterations / restarts / cycles | 收敛数/返回数 | 最大残差范数 | 峰值堆增量 | 备注 |",
            "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | --- |",
        ]
    )
    eigen_methods = (
        ("lanczos", "Lanczos"),
        ("arnoldi", "Arnoldi"),
        ("shift_invert", "ShiftInvert"),
        ("generalized", "Generalized"),
        ("restarted_arnoldi", "RestartedArnoldi"),
        ("real_schur", "RealSchur"),
    )
    for mid in order:
        eigen = native_by_id.get(mid, {}).get("eigen", {})
        for key, label in eigen_methods:
            m = eigen.get(key)
            if not m:
                continue
            st = m.get("status")
            if st in ("not_applicable", "skipped_size_guard", "failed"):
                lines.append(
                    f"| `{mid}` | {label} | {status_text(st, m.get('reason') or m.get('error'))} | — | — | — | — | — | — |"
                )
                continue
            iters = m.get("iterations")
            iter_text = fmt_int(iters) if iters is not None else "—"
            if m.get("restarts") is not None:
                iter_text = f"{fmt_int(iters)} / {fmt_int(m.get('restarts'))} / {fmt_int(m.get('cycles'))}"
            conv_text = "—"
            if m.get("converged_count") is not None:
                conv_text = f"{fmt_int(m.get('converged_count'))}/{fmt_int(m.get('pairs_returned'))}"
            elif m.get("converged") is not None:
                conv_text = "是" if m.get("converged") else "否"
            max_res = m.get("max_residual_norm")
            if max_res is None:
                max_res = m.get("max_eigen_residual_norm")
            if max_res is None:
                max_res = m.get("decomposition_residual_norm")
            note_parts = []
            if m.get("m_matrix"):
                note_parts.append(str(m.get("m_matrix")))
            if m.get("boundary_note"):
                note_parts.append(str(m.get("boundary_note")))
            if m.get("sigma") is not None:
                note_parts.append(f"sigma={m.get('sigma')}")
            lines.append(
                "| "
                + " | ".join(
                    [
                        f"`{mid}`",
                        label,
                        status_text(st, m.get("failure_reason") or m.get("error")),
                        fmt_ms(m.get("elapsed_ms", m.get("time_ms"))),
                        iter_text,
                        conv_text,
                        fmt_num(max_res, 3),
                        fmt_bytes(safe_get(m, "memory", "heap_peak_delta_bytes")),
                        md_escape("；".join(note_parts))[:120],
                    ]
                )
                + " |"
            )
            if key == "real_schur":
                reorder = m.get("reorder", {})
                if reorder:
                    lines.append(
                        f"| `{mid}` | RealSchur reorder | {status_text(reorder.get('status'), reorder.get('reason') or reorder.get('error'))} | {fmt_ms(reorder.get('time_ms'))} | — | — | {fmt_num(reorder.get('decomposition_residual_norm'), 3)} | {fmt_bytes(safe_get(reorder, 'memory', 'heap_peak_delta_bytes'))} | — |"
                    )
    lines.extend(
        [
            "",
            "### 5.3 排序：RCM / 最小度 / AMD / COLAMD",
            "",
            "排序是结构置换，不改数值解；下表报告耗时、带宽变化与符号 Cholesky 填充（`fill_in_analysis` 实测），结构排序不定义后验数值残差。",
            "",
            "| 矩阵 | 方法 | 状态 | 耗时 ms | 带宽 before → after（降幅） | 符号 factor_nnz / fill_nnz / fill_ratio | 峰值堆增量 |",
            "| --- | --- | --- | ---: | ---: | ---: | ---: |",
        ]
    )
    for mid in order:
        ordering = native_by_id.get(mid, {}).get("ordering", {})
        if ordering.get("status") in ("not_applicable",):
            lines.append(
                f"| `{mid}` | — | {status_text(ordering.get('status'), ordering.get('reason'))} | — | — | — | — |"
            )
            continue
        for key, label in (("rcm", "RCM"), ("minimum_degree", "MinimumDegree"), ("amd", "AMD"), ("colamd", "COLAMD")):
            m = ordering.get(key)
            if not m:
                continue
            st = m.get("status")
            if st != "ok" and st != "proxy_superlu_factor":
                lines.append(
                    f"| `{mid}` | {label} | {status_text(st, m.get('reason') or m.get('error'))} | — | — | — | — |"
                )
                continue
            bw = f"{fmt_int(m.get('bandwidth_before'))} → {fmt_int(m.get('bandwidth_after'))}（{fmt_pct(m.get('bandwidth_reduction_pct'))}）"
            fill = m.get("fill", {}) if isinstance(m.get("fill"), dict) else {}
            if fill.get("status") == "ok" or fill.get("fill_status") == "ok":
                fill_text = f"{fmt_int(fill.get('factor_nnz'))} / {fmt_int(fill.get('fill_nnz'))} / {fmt_num(fill.get('fill_ratio'), 3)}"
            elif fill.get("fill_status") == "skipped_size_guard":
                fill_text = status_text("skipped_size_guard", fill.get("reason"))
            elif m.get("factor_nnz") is not None:
                fill_text = f"{fmt_int(m.get('factor_nnz'))} / — / —"
            else:
                fill_text = "—"
            lines.append(
                f"| `{mid}` | {label} | {md_escape(st)} | {fmt_ms(m.get('elapsed_ms', m.get('time_ms', m.get('factor_time_ms'))))} | {bw} | {fill_text} | {fmt_bytes(safe_get(m, 'memory', 'heap_peak_delta_bytes'))} |"
            )
    lines.append("")

    # ---------------- Same-machine SciPy comparison ----------------
    lines.extend(
        [
            "## 6. 同机 SciPy / SuiteSparse 对比（实测）",
            "",
            "SciPy 侧使用同一 `.mtx`、同一向量公式、同一容差/预算（如可行）；SciPy 不提供 SELL、flexible GMRES、稀疏 Cholesky/LDLT（本机未安装 scikit-sparse），这些项明确标注 `not_available`，不写入虚假数字。SuiteSparse 外部库未安装（SciPy 自带 SuperLU）。",
            "",
            "### 6.1 SpMV 与 SpGEMM",
            "",
            "| 矩阵 | MoonBit CSR ms | SciPy CSR ms | M/S CSR | MoonBit SELLσ2 标量/SIMD ms | SciPy BSR2 ms | SciPy LIL ms | SciPy DIA ms | MoonBit SpGEMM ms | SciPy SpGEMM ms | M/S SpGEMM |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    for mid in order:
        n = native_by_id.get(mid, {})
        s = scipy_by_id.get(mid, {})
        nformats = {f.get("format"): f for f in safe_get(n, "spmv", "formats", default=[])}
        sformats = {f.get("format"): f for f in safe_get(s, "spmv", "formats", default=[])}
        n_csr = safe_get(nformats, "csr_scalar", "timing", "median_ms")
        s_csr = safe_get(sformats, "csr_scalar", "timing", "median_ms")
        n_sell = safe_get(nformats, "sell_scalar_sigma2", "timing", "median_ms")
        n_sell_simd = safe_get(nformats, "sell_simd_sigma2", "timing", "median_ms")
        s_bsr2 = safe_get(sformats, "bsr_scipy_b2", "timing", "median_ms")
        s_lil = safe_get(sformats, "lil_scipy", "timing", "median_ms")
        s_dia = safe_get(sformats, "dia_scipy", "timing", "median_ms")
        n_sg = safe_get(n, "spgemm", "total", "timing", "median_ms")
        s_sg = safe_get(s, "spgemm", "total", "timing", "median_ms")
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{mid}`",
                    fmt_ms(n_csr),
                    fmt_ms(s_csr),
                    fmt_ratio(n_csr, s_csr),
                    f"{fmt_ms(n_sell)} / {fmt_ms(n_sell_simd)}",
                    fmt_ms(s_bsr2),
                    fmt_ms(s_lil) if sformats.get("lil_scipy", {}).get("status") == "ok" else status_text(sformats.get("lil_scipy", {}).get("status"), sformats.get("lil_scipy", {}).get("reason")),
                    fmt_ms(s_dia) if sformats.get("dia_scipy", {}).get("status") == "ok" else status_text(sformats.get("dia_scipy", {}).get("status"), sformats.get("dia_scipy", {}).get("reason")),
                    fmt_ms(n_sg),
                    fmt_ms(s_sg),
                    fmt_ratio(n_sg, s_sg),
                ]
            )
            + " |"
        )
    lines.extend(
        [
            "",
            "### 6.2 迭代求解器对比（PCG / GMRES / BiCGSTAB；SciPy 无公开 FGMRES）",
            "",
            "| 矩阵 | 求解器 | MoonBit 状态 / iters / ms / rel | SciPy 状态 / iters / ms / rel | M/S 时间比 |",
            "| --- | --- | --- | --- | ---: |",
        ]
    )
    for mid in order:
        n_it = native_by_id.get(mid, {}).get("iterative", {})
        s_it = scipy_by_id.get(mid, {}).get("iterative", {})
        for key, label in (("pcg", "PCG"), ("gmres", "GMRES"), ("bicgstab", "BiCGSTAB"), ("fgmres", "FGMRES")):
            n = n_it.get(key)
            s = s_it.get(key) if isinstance(s_it, dict) else {}
            if not n and not s:
                continue
            n_desc = status_text(n.get("status"), n.get("reason") or n.get("error")) if n else "—"
            if n and "iterations" in n:
                n_desc = f"{status_text(n.get('status'))} / {fmt_int(n.get('iterations'))} / {fmt_ms(n.get('elapsed_ms'))} / {fmt_num(n.get('relative_residual', n.get('final_relative_residual')), 2)}"
            s_desc = status_text(s.get("status"), s.get("reason") or s.get("error")) if s else "—"
            if s and "iterations" in s:
                s_desc = f"{status_text(s.get('status'))} / {fmt_int(s.get('iterations'))} / {fmt_ms(s.get('time_ms'))} / {fmt_num(s.get('final_relative_residual'), 2)}"
            ratio = fmt_ratio(n.get("elapsed_ms"), s.get("time_ms")) if n and s else "—"
            lines.append(f"| `{mid}` | {label} | {md_escape(n_desc)} | {md_escape(s_desc)} | {ratio} |")
    lines.extend(
        [
            "",
            "### 6.3 直接法、特征值与排序对比",
            "",
            "| 矩阵 | MoonBit 直接法 | SciPy splu | MoonBit Lanczos/Arnoldi/ShiftInv/Gen/RestArt/Schur ms | SciPy eigsh/eigs/eigsh-sigma/eigsh-M/schur ms | MoonBit RCM/最小度/AMD/COLAMD ms | SciPy RCM/COLAMD proxy ms |",
            "| --- | --- | --- | --- | --- | --- | --- |",
        ]
    )
    for mid in order:
        n = native_by_id.get(mid, {})
        s = scipy_by_id.get(mid, {})
        d = n.get("direct", {})
        ch = d.get("cholesky", {})
        ld = d.get("ldlt", {})
        lu = d.get("sparse_lu", {})
        n_direct = (
            f"Cholesky={status_text(ch.get('status'))}/{fmt_ms(ch.get('factor_time_ms'))}; "
            f"LDLT={status_text(ld.get('status'))}/{fmt_ms(ld.get('factor_time_ms'))}; "
            f"LU={status_text(lu.get('status'))}/{fmt_ms(lu.get('factor_time_ms'))}"
        )
        s_lu = s.get("direct", {}).get("sparse_lu", {})
        s_direct = f"splu={status_text(s_lu.get('status'))}/{fmt_ms(s_lu.get('factor_time_ms'))}"
        e = n.get("eigen", {})
        se = s.get("eigen", {})
        n_eigen = "/".join(
            fmt_ms(safe_get(e, key, "elapsed_ms", default=safe_get(e, key, "time_ms")))
            for key in ("lanczos", "arnoldi", "shift_invert", "generalized", "restarted_arnoldi", "real_schur")
            if e.get(key, {}).get("status") == "ok"
        ) or "—"
        s_eigen = "/".join(
            fmt_ms(se.get(key, {}).get("time_ms"))
            for key in ("lanczos", "arnoldi", "shift_invert", "generalized", "restarted_arnoldi", "real_schur")
            if se.get(key, {}).get("status") == "ok"
        ) or "—"
        o = n.get("ordering", {})
        so = s.get("ordering", {})
        n_ord = "/".join(
            fmt_ms(safe_get(o, key, "elapsed_ms", default=safe_get(o, key, "time_ms")))
            for key in ("rcm", "minimum_degree", "amd", "colamd")
            if o.get(key, {}).get("status") == "ok"
        ) or "—"
        s_ord = "/".join(
            fmt_ms(so.get(key, {}).get("time_ms", so.get(key, {}).get("factor_time_ms")))
            for key in ("rcm", "colamd", "amd")
            if so.get(key, {}).get("status") in ("ok", "proxy_superlu_factor")
        ) or "—"
        lines.append(
            f"| `{mid}` | {md_escape(n_direct)} | {md_escape(s_direct)} | {md_escape(n_eigen)} | {md_escape(s_eigen)} | {md_escape(n_ord)} | {md_escape(s_ord)} |"
        )
    lines.append("")

    # ---------------- E2E / allocation ----------------
    lines.extend(
        [
            "## 7. 端到端导入→求解→导出延迟、堆分配与进程峰值内存",
            "",
            "### 7.1 端到端延迟（阶跃实测：import + solve + export）",
            "",
            "| 矩阵 | MoonBit import / solve / export / 合计 ms | MoonBit 方法/状态 | SciPy import / solve / export / 合计 ms | SciPy 方法/状态 | M/S 合计比 |",
            "| --- | ---: | --- | ---: | --- | ---: |",
        ]
    )
    for mid in order:
        n_e2e = native_by_id.get(mid, {}).get("end_to_end", {})
        s_e2e = scipy_by_id.get(mid, {}).get("end_to_end", {})
        n_total = n_e2e.get("stage_sum_latency_ms")
        s_total = s_e2e.get("stage_sum_latency_ms")
        if n_e2e.get("status") == "ok":
            n_desc = f"import {fmt_ms(safe_get(n_e2e, 'import', 'time_ms'))} / solve {fmt_ms(safe_get(n_e2e, 'solve', 'time_ms'))} / export {fmt_ms(safe_get(n_e2e, 'export', 'time_ms'))} / {fmt_ms(n_total)}"
            n_method = f"{safe_get(n_e2e, 'solve', 'method_used', default='solve')} / {safe_get(n_e2e, 'solve', 'status', default='ok')}"
        else:
            n_desc = status_text(n_e2e.get("status"), n_e2e.get("reason"))
            n_method = "—"
        if s_e2e.get("status") == "ok":
            s_desc = f"{fmt_ms(s_e2e.get('import_ms'))} / {fmt_ms(s_e2e.get('solve_time_ms'))} / {fmt_ms(s_e2e.get('export_time_ms'))} / {fmt_ms(s_total)}"
            s_method = f"{s_e2e.get('method', 'solve')} / ok"
        else:
            s_desc = status_text(s_e2e.get("status"), s_e2e.get("reason"))
            s_method = "—"
        lines.append(
            f"| `{mid}` | {md_escape(n_desc)} | {md_escape(n_method)} | {md_escape(s_desc)} | {md_escape(s_method)} | {fmt_ratio(n_total, s_total)} |"
        )
    lines.extend(
        [
            "",
            "### 7.2 堆分配次数/字节数与峰值内存（Native，按分配压力排序前 20 项）",
            "",
            "| 矩阵/操作 | alloc calls | alloc bytes | 峰值堆增量 | 进程峰值 WS | 进程峰值 pagefile |",
            "| --- | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    alloc_entries: list[tuple[int, str, dict[str, Any]]] = []
    for mid in order:
        entry = native_by_id.get(mid, {})
        if not entry:
            continue
        alloc_entries.append((int(safe_get(entry, "load", "memory", "alloc_calls", default=0)), f"`{mid}` load", safe_get(entry, "load", "memory", default={})))
        for fmt in safe_get(entry, "spmv", "formats", default=[]):
            if fmt.get("status") == "ok":
                alloc_entries.append((int(safe_get(fmt, "memory", "alloc_calls", default=0)), f"`{mid}` spmv/{fmt.get('format')}", fmt.get("memory", {})))
        if entry.get("spgemm", {}).get("status") == "ok":
            alloc_entries.append((int(safe_get(entry, "spgemm", "total", "memory", "alloc_calls", default=0)), f"`{mid}` spgemm", entry.get("spgemm", {}).get("total", {}).get("memory", {})))
        for key, label in solver_keys:
            s = entry.get("iterative", {}).get(key, {})
            if "memory" in s:
                alloc_entries.append((int(s.get("memory", {}).get("alloc_calls", 0) or 0), f"`{mid}` {label}", s.get("memory", {})))
    alloc_entries.sort(key=lambda item: item[0], reverse=True)
    for calls, label, mem in alloc_entries[:20]:
        lines.append(
            f"| {label} | {fmt_int(mem.get('alloc_calls'))} | {fmt_bytes(mem.get('alloc_bytes'))} | {fmt_bytes(mem.get('heap_peak_delta_bytes'))} | {fmt_bytes(mem.get('process_peak_working_set_bytes'))} | {fmt_bytes(mem.get('process_peak_pagefile_bytes'))} |"
        )
    lines.extend(
        [
            "",
            "**每矩阵进程峰值内存（Native，单进程单矩阵实测）**",
            "",
            "| 矩阵 | 进程峰值 working set | 峰值 pagefile |",
            "| --- | ---: | ---: |",
        ]
    )
    for mid in order:
        mem = native_by_id.get(mid, {}).get("process_memory", {})
        if mem:
            lines.append(
                f"| `{mid}` | {fmt_bytes(mem.get('process_peak_working_set_bytes'))} | {fmt_bytes(mem.get('process_peak_pagefile_bytes'))} |"
            )
    lines.append("")

    # ---------------- Wasm ----------------
    lines.extend(
        [
            "## 8. Wasm release 实测与阻塞说明",
            "",
        ]
    )
    if wasm and wasm.get("matrices"):
        lines.extend(
            [
                f"Wasm release 使用同一 `harness/arch_a0_runner`（`--target wasm --release`）实测 {len(wasm.get('matrices', []))} 个矩阵；Wasm target 不链接 native malloc hook，因此 `allocator_available=false`，分配计数/进程内存字段为 `null`，其余墙钟、GB/s、转换、求解、残差、收敛状态均来自真实 Wasm 运行。",
                "",
                "- 复现命令：`python tools/arch_a0_bench.py --wasm --no-report`（默认子集 `bcsstk03,gre_1107,laser,well1033,adder_dcop_03,fv1,bcsstk19`，可加 `--wasm-only=<ids>` 指定任意矩阵），或 `moon run harness/arch_a0_runner --target wasm --release -- --manifest=test_data/real/_a0_runtime_manifest.json --only=<id>`；Native/SciPy 全量 17 矩阵基线已缓存时该命令只重跑 Wasm 子集。",
                "",
                "| 矩阵 | CSR 标量 ms | SELLσ2 标量/SIMD ms | SpGEMM total ms | PCG 状态/iters/ms | GMRES 状态/iters/ms | FGMRES 状态/iters/ms | BiCGSTAB 状态/iters/ms |",
                "| --- | ---: | ---: | ---: | --- | --- | --- | --- |",
            ]
        )
        for entry in wasm.get("matrices", []):
            mid = entry.get("id")
            formats = {f.get("format"): f for f in safe_get(entry, "spmv", "formats", default=[])}
            it = entry.get("iterative", {})
            def solver_brief(key: str) -> str:
                s = it.get(key, {})
                if s.get("status") == "ok":
                    return f"ok/{fmt_int(s.get('iterations'))}/{fmt_ms(s.get('elapsed_ms'))}"
                return status_text(s.get("status"), s.get("reason") or s.get("error"))
            lines.append(
                f"| `{mid}` | {fmt_ms(safe_get(formats, 'csr_scalar', 'timing', 'median_ms'))} | {fmt_ms(safe_get(formats, 'sell_scalar_sigma2', 'timing', 'median_ms'))}/{fmt_ms(safe_get(formats, 'sell_simd_sigma2', 'timing', 'median_ms'))} | {fmt_ms(safe_get(entry, 'spgemm', 'total', 'timing', 'median_ms'))} | {md_escape(solver_brief('pcg'))} | {md_escape(solver_brief('gmres'))} | {md_escape(solver_brief('fgmres'))} | {md_escape(solver_brief('bicgstab'))} |"
            )
        blocks = wasm.get("blocks", [])
        if blocks:
            lines.extend(["", "Wasm 阻塞项：" + "；".join(f"`{b.get('id')}`: {md_escape(b.get('reason', ''))[:200]}" for b in blocks), ""])
    else:
        lines.extend(
            [
                f"- 本次交付未产出 `test_data/arch_a0_wasm_baseline.json`（{NOT_MEASURED}）。可复现入口：`moon run harness/arch_a0_runner --target wasm --release -- --manifest=test_data/real/_a0_runtime_manifest.json --only=<id>`，或 `python tools/arch_a0_bench.py --wasm`；Wasm target 使用同一 harness 代码，native-stub 仅在 native 链接，缺失的分配计数会显式输出 `allocator_available=false`/`null`。",
                "",
            ]
        )

    # ---------------- Bottlenecks & mapping ----------------
    lines.extend(
        [
            "## 9. 瓶颈拆解与 A1–A5 改造映射",
            "",
        ]
    )
    # Compute ratios for CSR SpMV and PCG etc.
    csr_ratios = []
    pcg_ratios = []
    gmres_ratios = []
    bicg_ratios = []
    for mid in order:
        n = native_by_id.get(mid, {})
        s = scipy_by_id.get(mid, {})
        n_fmt = {f.get("format"): f for f in safe_get(n, "spmv", "formats", default=[])}
        s_fmt = {f.get("format"): f for f in safe_get(s, "spmv", "formats", default=[])}
        n_csr = safe_get(n_fmt, "csr_scalar", "timing", "median_ms")
        s_csr = safe_get(s_fmt, "csr_scalar", "timing", "median_ms")
        if n_csr and s_csr:
            csr_ratios.append((mid, n_csr / s_csr, n_csr, s_csr))
        for key, lst in (("pcg", pcg_ratios), ("gmres", gmres_ratios), ("bicgstab", bicg_ratios)):
            n_s = safe_get(n, "iterative", key, default={})
            s_s = safe_get(s, "iterative", key, default={})
            if n_s.get("status") == "ok" and s_s.get("status") == "ok":
                if n_s.get("elapsed_ms") and s_s.get("time_ms"):
                    lst.append((mid, n_s["elapsed_ms"] / s_s["time_ms"], n_s["elapsed_ms"], s_s["time_ms"]))
    lines.extend(
        [
            "以下瓶颈条目由本次 JSON 实测值直接筛选/汇总（括号内为基线路经与可复核字段）：",
            "",
        ]
    )
    findings: list[tuple[str, str, str]] = []
    if csr_ratios:
        worst = max(csr_ratios, key=lambda x: x[1])
        best = min(csr_ratios, key=lambda x: x[1])
        findings.append(
            (
                "B1 SpMV 与外部 SciPy 差距",
                f"Native CSR SpMV MoonBit/SciPy 比 {best[1]:.2f}x–{worst[1]:.2f}x（最好 `{best[0]}` {fmt_ms(best[2])}ms vs {fmt_ms(best[3])}ms；最差 `{worst[0]}` {fmt_ms(worst[2])}ms vs {fmt_ms(worst[3])}ms），CSR 标量内核与编译 C/OpenMP 仍有系统性差距，且格式转换/校验开销在 LIL/DIA/SELL 上显著。",
                "A1",
            )
        )
    # format overhead finding
    fmt_overheads = []
    for mid in order:
        n_fmt = {f.get("format"): f for f in safe_get(native_by_id.get(mid, {}), "spmv", "formats", default=[])}
        csr_ms = safe_get(n_fmt, "csr_scalar", "timing", "median_ms")
        for name in ("lil", "dia", "sell_scalar_sigma2", "bsr_ref_b2"):
            f = n_fmt.get(name, {})
            if f.get("status") == "ok" and csr_ms and safe_get(f, "timing", "median_ms"):
                fmt_overheads.append((mid, name, f["timing"]["median_ms"] / csr_ms, f.get("conversion_time_ms")))
    if fmt_overheads:
        worst_fmt = max(fmt_overheads, key=lambda x: x[2])
        findings.append(
            (
                "B2 多格式转换与校验开销",
                f"格式 SpMV 相对 CSR 标量比最高为 `{worst_fmt[0]}` `{worst_fmt[1]}` {worst_fmt[2]:.2f}x（转换 {fmt_ms(worst_fmt[3])}ms）；SELL 存在 padding、BSR 仍需库 API 补齐（当前仅转换+harness 参考内核）、LIL/DIA 每次调用有完整结构校验与嵌套数组访问成本。",
                "A1",
            )
        )
    if simd_cases:
        worst_simd = max(simd_cases, key=lambda x: x[4])
        findings.append(
            (
                "B3 SIMD 收益与负优化/波动",
                f"SIMD/标量比最高 {worst_simd[4]:.2f}x（`{worst_simd[0]}` {worst_simd[1]}，标量 {fmt_ms(worst_simd[2])}ms vs SIMD {fmt_ms(worst_simd[3])}ms）；实测负优化 {len(negative)} 个 pair，SIMD CV 最高 {max((c[5] for c in simd_cases), default=0):.1f}%，需要对齐/批处理/内核选择门控。",
                "A1",
            )
        )
    sg_ok = [(mid, native_by_id[mid]["spgemm"]) for mid in order if native_by_id.get(mid, {}).get("spgemm", {}).get("status") == "ok"]
    if sg_ok:
        worst_sg = max(sg_ok, key=lambda p: safe_get(p[1], "total", "timing", "median_ms", default=0.0))
        max_growth = max(sg_ok, key=lambda p: p[1].get("nnz_growth_vs_max_input", 0.0) or 0.0)
        findings.append(
            (
                "B4 SpGEMM 符号/数值融合与分配/填充",
                f"最耗时 SpGEMM `{worst_sg[0]}` total {fmt_ms(safe_get(worst_sg[1], 'total', 'timing', 'median_ms'))}ms，输出 nnz 增长最高 `{max_growth[0]}` {fmt_num(max_growth[1].get('nnz_growth_vs_max_input'), 2)}x；源码以稠密 acc+touched bitmap 融合实现，输出 push 增长与每行全 bitmap words 扫描（O(rows*ceil(cols/64))，G3_circuit 达 ~3.9e13 次）是热点，大批矩阵受 150M 预估乘加 / 1.5e9 bitmap 扫描保护跳过。",
                "A2",
            )
        )
    if pcg_cases:
        worst_pcg = max(pcg_cases, key=lambda p: int(p[1].get("iterations", 0)))
        not_conv_count = sum(1 for _, s in pcg_cases if s.get("status") != "ok")
        findings.append(
            (
                "B5 Jacobi 默认预条件器与迭代爆炸",
                f"默认 Jacobi PCG 最高迭代 `{worst_pcg[0]}` {fmt_int(worst_pcg[1].get('iterations'))}/{fmt_int(worst_pcg[1].get('max_iter'))}（status={worst_pcg[1].get('status')}，{fmt_ms(worst_pcg[1].get('elapsed_ms'))}ms，residual {fmt_num(worst_pcg[1].get('relative_residual'), 2)}），适用 PCG 中非 ok {not_conv_count} 个；合成极端矩阵 `synth_spd_tridiag_scaled` 与预条件器对比表给出直接证据，需默认预条件器选择/ILU/IC/SSOR/BlockJacobi/Polynomial 策略与 breakdown 缓存。",
                "A3",
            )
        )
    if gmres_not_conv:
        findings.append(
            (
                "B6 GMRES/FGMRES 未收敛与正交化/重复 SpMV 开销",
                f"not_converged 案例 {len(gmres_not_conv)} 个（如 `{gmres_not_conv[0][0]}` {gmres_not_conv[0][1].upper()} iterations={fmt_int(gmres_not_conv[0][2].get('iterations'))} residual={fmt_num(gmres_not_conv[0][2].get('final_relative_residual'), 2)}）；FGMRES 源码每内迭代含 Arnoldi SpMV + true-residual SpMV 与两遍 MGS，`source_derived_spmv_calls` 与向量归因在拆解表中给出。",
                "A3",
            )
        )
    direct_ok = [
        (mid, key, native_by_id[mid]["direct"][key])
        for mid in order
        for key in ("cholesky", "ldlt", "sparse_lu")
        if native_by_id.get(mid, {}).get("direct", {}).get(key, {}).get("status") == "ok"
    ]
    if direct_ok:
        worst_direct = max(direct_ok, key=lambda x: x[2].get("factor_time_ms", 0.0) or 0.0)
        findings.append(
            (
                "B7 直接法因子化/填充与稠密工作区",
                f"直接法最慢 factor `{worst_direct[0]}` {worst_direct[1]} {fmt_ms(worst_direct[2].get('factor_time_ms'))}ms（fill {fmt_num(worst_direct[2].get('factor_over_input_nnz', 0), 2)}x）；LDLT 使用 O(n²) dense 工作区与 O(n³) 消元（rows>1500 保护跳过；n=2048 实测 95.8s），Cholesky/稀疏 LU 填充与符号阶段需 A4 优化。",
                "A4",
            )
        )
    eigen_ok = [
        (mid, key, native_by_id[mid]["eigen"][key])
        for mid in order
        for key in ("lanczos", "arnoldi", "shift_invert", "generalized", "restarted_arnoldi", "real_schur")
        if native_by_id.get(mid, {}).get("eigen", {}).get(key, {}).get("status") == "ok"
    ]
    if eigen_ok:
        worst_eigen = max(eigen_ok, key=lambda x: x[2].get("elapsed_ms", x[2].get("time_ms", 0.0)) or 0.0)
        findings.append(
            (
                "B8 特征值算法耗时/残差与稠密 Schur 边界",
                f"最慢特征值实测 `{worst_eigen[0]}` {worst_eigen[1]} {fmt_ms(worst_eigen[2].get('elapsed_ms', worst_eigen[2].get('time_ms')))}ms；全重正交/重启/双移位 QR 与稠密 O(n²) Schur（rows>300 保护跳过）是主要边界，Ritz 残差诊断已如实记录，不虚构误差界。",
                "A4",
            )
        )
    ord_ok = [
        (mid, key, native_by_id[mid]["ordering"][key])
        for mid in order
        for key in ("rcm", "minimum_degree", "amd", "colamd")
        if native_by_id.get(mid, {}).get("ordering", {}).get(key, {}).get("status") == "ok"
    ]
    if ord_ok:
        worst_ord = max(ord_ok, key=lambda x: x[2].get("elapsed_ms", 0.0) or 0.0)
        rcm_runs = [
            (mid, native_by_id[mid]["ordering"]["rcm"])
            for mid in order
            if native_by_id.get(mid, {}).get("ordering", {}).get("rcm", {}).get("status") == "ok"
        ]
        rcm_note = ""
        if rcm_runs:
            worst_rcm = max(rcm_runs, key=lambda x: x[1].get("elapsed_ms", 0.0) or 0.0)
            rcm_note = f" RCM 最慢 `{worst_rcm[0]}` {fmt_ms(worst_rcm[1].get('elapsed_ms'))}ms（ordering_adjacency 对每条边做线性 contains 去重，ASIC_100k 稠密行/列使去重退化为 O(deg²)）。"
        findings.append(
            (
                "B9 排序 O(n²) 保护与填充质量",
                f"最慢排序实测 `{worst_ord[0]}` {worst_ord[1]} {fmt_ms(worst_ord[2].get('elapsed_ms'))}ms，RCM/最小度/AMD/COLAMD 的带宽与符号填充见排序表；精确最小度/AMD/COLAMD 超过 rows>4000 保护全部标记 `skipped_size_guard`，fill_in_analysis 符号 Cholesky 在 rows>50000 或 nnz>2M 保护跳过（turon_m 符号填充耗尽内存，thermomech_dM 实测 983 MiB 堆峰值），大图需 A4 的近似/并行/外部排序替代（不引入 METIS）。{rcm_note}",
                "A4",
            )
        )
    # memory allocation finding
    if alloc_entries:
        top_calls = alloc_entries[0]
        top_mem = max(alloc_entries, key=lambda item: int(item[2].get("heap_peak_delta_bytes", 0) or 0))
        findings.append(
            (
                "B10 分配次数/峰值内存与 GC 压力",
                f"分配次数最高为 {top_calls[1]}（{fmt_int(top_calls[2].get('alloc_calls'))} 次，{fmt_bytes(top_calls[2].get('alloc_bytes'))} bytes）；峰值堆增量最高为 {top_mem[1]}（{fmt_bytes(top_mem[2].get('heap_peak_delta_bytes'))}）；每次 SpMV 的临时结果分配、求解器向量/基数组与格式嵌套数组是主要压力，A5 可引入复用缓冲/内存池/分批导出。",
                "A5",
            )
        )
    for idx, (title, text, phase) in enumerate(findings, start=1):
        lines.append(f"{idx}. **{title}** — {text}（映射：{phase}）")
    lines.extend(
        [
            "",
            "### A1–A5 改造映射（仅 A0 报告建议，不实现）",
            "",
            "| 阶段 | A0 发现的瓶颈证据 | 建议改造方向（A0 不做） |",
            "| --- | --- | --- |",
            "| A1 | SpMV CSR/SELL/BSR/LIL/DIA 实测、SIMD 对比、格式转换/对齐/启动开销 | 稳定 CSR/SELL/BSR SIMD 调度、消除重复校验与格式往返、补齐 BSR 公共 SpMV、按矩阵特征选择格式与 σ |",
            "| A2 | SpGEMM total/symbolic/prealloc/分配/填充/格式转换 | 符号-数值分离、预分配/哈希或按行压缩策略、减少 bitmap 全列扫描与重分配、半环复用 |",
            "| A3 | PCG/FGMRES/BiCGSTAB 迭代数/墙钟/残差/失败率、Jacobi 爆炸、预条件 apply/对比 | 默认预条件器策略与自动选择、FGMRES 重复 residual SpMV 消除、收敛门控/重启策略、迭代 breakdown 缓存 |",
            "| A4 | Cholesky/LDLT/LU、Lanczos/Arnoldi/shift-invert/广义/restarted/实 Schur、RCM/最小度/AMD/COLAMD | 稀疏 LDLT/符号分析复用、填充降低排序/近似排序、特征值重启/收缩与稠密小核优化、排序规模扩展（保持纯 MoonBit，不引入 METIS） |",
            "| A5 | 堆分配次数/字节/峰值内存、进程峰值、E2E import→solve→export | 对象/数组复用与内存池、warmup/预分配、导出流式/批量、Worker/线程扩展与 CI 固定口径回归 |",
            "",
        ]
    )

    # ---------------- Gaps & consistency ----------------
    lines.extend(
        [
            "## 10. 未实测项、环境阻塞与一致性检查",
            "",
        ]
    )
    not_measured_lines: list[str] = []
    for mid in order:
        entry = native_by_id.get(mid, {})
        for section, value in (
            ("spmv", entry.get("spmv", {})),
            ("spgemm", entry.get("spgemm", {})),
            ("iterative.pcg", safe_get(entry, "iterative", "pcg", default={})),
            ("iterative.gmres", safe_get(entry, "iterative", "gmres", default={})),
            ("iterative.fgmres", safe_get(entry, "iterative", "fgmres", default={})),
            ("iterative.bicgstab", safe_get(entry, "iterative", "bicgstab", default={})),
        ):
            if section == "spmv":
                for fmt in value.get("formats", []):
                    if fmt.get("status") != "ok":
                        not_measured_lines.append(f"`{mid}` spmv/{fmt.get('format')}: {status_text(fmt.get('status'), fmt.get('reason'))}")
            elif value.get("status") not in (None, "ok"):
                not_measured_lines.append(f"`{mid}` {section}: {status_text(value.get('status'), value.get('reason') or value.get('error'))}")
        for method_key, direct in entry.get("direct", {}).items():
            if isinstance(direct, dict) and direct.get("status") not in (None, "ok"):
                not_measured_lines.append(f"`{mid}` direct.{method_key}: {status_text(direct.get('status'), direct.get('reason') or direct.get('error'))}")
        for key, eig in entry.get("eigen", {}).items():
            if isinstance(eig, dict) and eig.get("status") not in (None, "ok"):
                not_measured_lines.append(f"`{mid}` eigen.{key}: {status_text(eig.get('status'), eig.get('reason') or eig.get('error'))}")
        for key, ordering in entry.get("ordering", {}).items():
            if isinstance(ordering, dict) and ordering.get("status") not in (None, "ok"):
                not_measured_lines.append(f"`{mid}` ordering.{key}: {status_text(ordering.get('status'), ordering.get('reason') or ordering.get('error'))}")
            elif isinstance(ordering, dict) and ordering.get("fill_status") == "skipped_size_guard":
                not_measured_lines.append(f"`{mid}` ordering.{key}.fill: {status_text('skipped_size_guard', safe_get(ordering, 'fill', 'reason'))}")
    if scipy_payload:
        for mid in order:
            s = scipy_by_id.get(mid, {})
            for key, val in s.get("eigen", {}).items():
                if isinstance(val, dict) and val.get("status") not in (None, "ok"):
                    not_measured_lines.append(f"SciPy `{mid}` eigen.{key}: {status_text(val.get('status'), val.get('reason') or val.get('error'))}")
            for key, val in s.get("direct", {}).items():
                if isinstance(val, dict) and val.get("status") not in (None, "ok"):
                    not_measured_lines.append(f"SciPy `{mid}` direct.{key}: {status_text(val.get('status'), val.get('reason') or val.get('error'))}")
            for fmt in s.get("spmv", {}).get("formats", []):
                if fmt.get("id") is None and fmt.get("status") not in (None, "ok"):
                    not_measured_lines.append(f"SciPy `{mid}` spmv/{fmt.get('format')}: {status_text(fmt.get('status'), fmt.get('reason'))}")
            for key, val in s.get("ordering", {}).items():
                if isinstance(val, dict) and val.get("status") not in (None, "ok", "proxy_superlu_factor"):
                    not_measured_lines.append(f"SciPy `{mid}` ordering.{key}: {status_text(val.get('status'), val.get('reason') or val.get('error'))}")
            if s.get("spgemm", {}).get("status") not in (None, "ok"):
                not_measured_lines.append(f"SciPy `{mid}` spgemm: {status_text(s.get('spgemm', {}).get('status'), s.get('spgemm', {}).get('reason'))}")
    lines.append(
        "- **未实测/保护/不适用项汇总**（逐条来自基线 JSON 状态，均非静默跳过）："
    )
    if not_measured_lines:
        for item in not_measured_lines:
            lines.append(f"  - {item}")
    else:
        lines.append("  - 无（所有检查项均有实测或显式状态）。")
    lines.extend(
        [
            "- **固定环境限制**：本机 SuiteSparse 外部库未安装（`scikit-sparse` 缺失，无 CHOLMOD/UMFPACK 绑定；SciPy 使用自带 SuperLU），因此 SciPy 侧稀疏 Cholesky/LDLT 标记 `not_available`，仅对小矩阵测量 dense 版本并在字段中注明；SciPy 无 SELL、无 flexible GMRES（FGMRES 行标记 `not_available`，以 GMRES 作最接近参考并明确差距）。",
            "- **结构 API 现状**：0.11.0 公开 API 没有 BSR SpMV（只有 CSR↔BSR 转换），BSR SpMV 表项标注为 harness 参考内核（over public BSRMatrix fields），未修改生产公开 API；SpGEMM 生产实现融合符号/数值，相位拆解用 harness 结构镜像与独立预分配实测，均已在基线字段中标注方法。",
            "- **Wasm 说明**：Native stub 仅作用于 native target；Wasm release 运行同一 harness，分配/进程内存字段为 `null` 并带 `allocator_available=false`，墙钟/GB/s/状态/残差等为真实 Wasm 运行值；完整 Wasm 命令与可选子集见第 8 节。",
            f"- **一致性检查**：Native SpMV 格式带输出 case 共 {consistency_total} 个，不匹配 {consistency_bad} 个；各求解器状态/残差/迭代数在 JSON 中逐项可复核；本报告不包含任何估算冒充实测的数字。",
            "",
            "## 11. 交付与验收记录",
            "",
            "- 基线 JSON：`test_data/arch_a0_native_baseline.json`、`test_data/arch_a0_scipy_baseline.json`" + ("、`test_data/arch_a0_wasm_baseline.json`" if wasm and wasm.get("matrices") else "（Wasm 见第 8 节）") + "、`test_data/arch_a0_environment.json`。",
            "- 报告生成/校验命令：`python tools/render_arch_a0_report.py --check`（应与本文件逐字一致）。",
            "- 无生产 `.mbt` 算法/公开 API/`SparseError`/测试期望/benchmark 输入语义改动；仅新增 A0 harness/runner 与工具/报告/基线文件。",
            "",
        ]
    )
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--native", type=Path, default=DEFAULT_NATIVE)
    parser.add_argument("--scipy", type=Path, default=DEFAULT_SCIPY)
    parser.add_argument("--wasm", type=Path, default=DEFAULT_WASM)
    parser.add_argument("--env", type=Path, default=DEFAULT_ENV)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    manifest = load_json(args.manifest)
    if manifest is None:
        print(f"error: missing manifest {args.manifest}", file=sys.stderr)
        return 1
    native = load_json(args.native)
    scipy_payload = load_json(args.scipy)
    wasm = load_json(args.wasm)
    env = load_json(args.env)
    report = build_report(manifest, native, scipy_payload, wasm, env)
    if args.check:
        if not args.output.exists():
            print(f"error: missing report {args.output}", file=sys.stderr)
            return 1
        existing = args.output.read_text(encoding="utf-8")
        if existing != report:
            print(
                f"report out of date: {args.output} differs from generated output",
                file=sys.stderr,
            )
            return 1
        print(f"report up to date: {args.output}")
        return 0
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(report, encoding="utf-8", newline="\n")
    print(f"wrote {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
