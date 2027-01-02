///|
fn a0_empty_mem() -> A0Mem {
  A0Mem::{
    available: false,
    alloc_calls: -1L,
    alloc_bytes: -1L,
    heap_peak_delta_bytes: -1L,
    heap_end_delta_bytes: -1L,
    process_peak_working_set_bytes: -1L,
    process_working_set_bytes: -1L,
    process_peak_pagefile_bytes: -1L,
  }
}

///|
fn a0_empty_timing() -> A0Timing {
  A0Timing::{
    median_ms: 0.0,
    min_ms: 0.0,
    max_ms: 0.0,
    mean_ms: 0.0,
    cv_pct: 0.0,
    samples_ms: [],
    batch: 0,
  }
}

///|
fn a0_csr_storage_bytes(csr : @core.SparseMatrix[Double]) -> Int64 {
  let nnz = csr.values.length().to_int64()
  let rows = (csr.row_ptr.length() - 1).to_int64()
  nnz * 12L + (rows + 1L) * 4L
}

///|
fn a0_sell_storage_bytes(sell : @core.SellMatrix) -> Int64 {
  sell.values.length().to_int64() * 12L +
  sell.slice_lengths.length().to_int64() * 4L +
  sell.slice_offsets.length().to_int64() * 4L +
  sell.row_lengths.length().to_int64() * 4L +
  sell.row_permutation.length().to_int64() * 4L +
  sell.inverse_permutation.length().to_int64() * 4L
}

///|
fn a0_bsr_storage_bytes(bsr : @core.BSRMatrix) -> Int64 {
  let mut block_values = 0L
  for block in bsr.blocks {
    block_values = block_values + block.length().to_int64()
  }
  block_values * 8L +
  bsr.block_col_indices.length().to_int64() * 4L +
  bsr.block_row_ptr.length().to_int64() * 4L
}

///|
fn a0_lil_storage_bytes(lil : @core.LILMatrix) -> Int64 {
  let mut nnz = 0L
  for row in lil.row_col_indices {
    nnz = nnz + row.length().to_int64()
  }
  nnz * 12L + lil.rows.to_int64() * 16L
}

///|
fn a0_dia_storage_bytes(dia : @core.DIAMatrix) -> Int64 {
  let mut cells = 0L
  for diagonal in dia.diagonals {
    cells = cells + diagonal.length().to_int64()
  }
  cells * 8L +
  dia.offsets.length().to_int64() * 4L +
  dia.offsets.length().to_int64() * 8L
}

///|
fn a0_spmv_gbps(effective_bytes : Int64, timing : A0Timing) -> Double {
  if timing.median_ms <= 0.0 {
    0.0
  } else {
    effective_bytes.to_double() / (timing.median_ms / 1000.0) / 1.0e9
  }
}

///|
fn a0_format_json(
  name : String,
  status : String,
  reason : String,
  sigma : Int32,
  block_size : Int32,
  has_timing : Bool,
  timing : A0Timing,
  mem : A0Mem,
  storage_bytes : Int64,
  effective_bytes : Int64,
  padded_nnz : Int32,
  padding_ratio : Double,
  conversion_ms : Double,
  conversion_mem : A0Mem,
  conversion_note : String,
  matches : Bool,
  max_abs_diff : Double,
  rel_l2_diff : Double,
) -> @json.Json {
  let gbps = if has_timing {
    a0_spmv_gbps(effective_bytes, timing)
  } else {
    0.0
  }
  @json.Json::object({
    "format": @json.Json::string(name),
    "status": @json.Json::string(status),
    "reason": @json.Json::string(reason),
    "sigma": real_bench_int_json(sigma),
    "block_size": real_bench_int_json(block_size),
    "has_timing": @json.Json::boolean(has_timing),
    "timing": a0_timing_json(timing),
    "memory": a0_mem_json(mem),
    "storage_bytes": real_bench_int64_json(storage_bytes),
    "effective_bytes": real_bench_int64_json(effective_bytes),
    "gbps": real_bench_double_json(gbps),
    "padded_nnz": real_bench_int_json(padded_nnz),
    "padding_ratio": real_bench_double_json(padding_ratio),
    "conversion_time_ms": real_bench_double_json(conversion_ms),
    "conversion_memory": a0_mem_json(conversion_mem),
    "conversion_note": @json.Json::string(conversion_note),
    "matches_csr": @json.Json::boolean(matches),
    "max_abs_diff": real_bench_double_json(max_abs_diff),
    "rel_l2_diff": real_bench_double_json(rel_l2_diff),
  })
}

///|
fn a0_spmv_csr(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Array[Double] {
  match @core.spmv(csr, x) {
    Ok(value) => value
    Err(_) => []
  }
}

///|
fn a0_spmv_lil(lil : @core.LILMatrix, x : Array[Double]) -> Array[Double] {
  match @core.spmv_lil(lil, x) {
    Ok(value) => value
    Err(_) => []
  }
}

///|
fn a0_spmv_dia(dia : @core.DIAMatrix, x : Array[Double]) -> Array[Double] {
  match @core.spmv_dia(dia, x) {
    Ok(value) => value
    Err(_) => []
  }
}

///|
/// Reference BSR SpMV over the public BSRMatrix fields. The 0.11.0 library
/// exposes BSR conversion APIs but no public BSR SpMV entry point; this
/// harness-side kernel measures BSR storage traversal without changing the
/// production API.
fn a0_spmv_bsr_reference(
  bsr : @core.BSRMatrix,
  x : Array[Double],
) -> Array[Double] {
  let block_size = bsr.block_size
  if block_size <= 0 || bsr.block_row_ptr.length() == 0 {
    return []
  }
  let block_area = block_size * block_size
  let block_rows = bsr.block_row_ptr.length() - 1
  let rows = block_rows * block_size
  let y = Array::make(rows, 0.0)
  for block_row = 0; block_row < block_rows; block_row = block_row + 1 {
    let start = bsr.block_row_ptr[block_row]
    let end = bsr.block_row_ptr[block_row + 1]
    if start < 0 || end < start || end > bsr.blocks.length() {
      return []
    }
    for position = start; position < end; position = position + 1 {
      let block = bsr.blocks[position]
      if block.length() < block_area {
        return []
      }
      let block_col = bsr.block_col_indices[position]
      let col_base = block_col * block_size
      for i = 0; i < block_size; i = i + 1 {
        let row = block_row * block_size + i
        if row >= rows {
          continue
        }
        let row_offset = i * block_size
        let mut sum = 0.0
        for j = 0; j < block_size; j = j + 1 {
          let col = col_base + j
          if col >= 0 && col < x.length() {
            sum = sum + block[row_offset + j] * x[col]
          }
        }
        y[row] = y[row] + sum
      }
    }
  }
  y
}

///|
fn a0_offdiag_diag_span(csr : @core.SparseMatrix[Double]) -> (Int32, Int32) {
  let rows = csr.row_ptr.length() - 1
  let mut min_offset = 0
  let mut max_offset = 0
  let mut seen = false
  for row = 0; row < rows; row = row + 1 {
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      let offset = csr.col_indices[position] - row
      if !seen {
        min_offset = offset
        max_offset = offset
        seen = true
      } else {
        if offset < min_offset {
          min_offset = offset
        }
        if offset > max_offset {
          max_offset = offset
        }
      }
    }
  }
  (min_offset, max_offset)
}

///|
fn a0_profile_spmv_formats(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  csr_result : Array[Double],
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  let cols = csr.cols
  let nnz = csr.values.length()
  let csr_bytes = a0_csr_storage_bytes(csr)
  let vector_bytes = (rows + cols).to_int64() * 8L
  let formats : Array[@json.Json] = []
  let sink = [0.0]

  // CSR scalar
  let scalar_f = fn() {
    let value = a0_spmv_csr(csr, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (scalar_timing, scalar_mem) = a0_bench(metrics, scalar_f, 20000.0, 5)
  formats.push(
    a0_format_json(
      "csr_scalar",
      "ok",
      "",
      0,
      0,
      true,
      scalar_timing,
      scalar_mem,
      csr_bytes,
      csr_bytes + vector_bytes,
      nnz,
      0.0,
      0.0,
      a0_empty_mem(),
      "in-place CSR input; no conversion",
      true,
      0.0,
      0.0,
    ),
  )

  // CSR SIMD
  let simd_f = fn() {
    let value = @core.spmv_simd(csr, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (simd_timing, simd_mem) = a0_bench(metrics, simd_f, 20000.0, 5)
  let simd_result = @core.spmv_simd(csr, x)
  let (simd_match, simd_max, simd_rel) = a0_compare_vectors(
    csr_result, simd_result,
  )
  formats.push(
    a0_format_json(
      "csr_simd",
      if simd_result.length() == rows {
        "ok"
      } else {
        "failed"
      },
      if simd_result.length() == rows {
        ""
      } else {
        "length mismatch"
      },
      0,
      0,
      true,
      simd_timing,
      simd_mem,
      csr_bytes,
      csr_bytes + vector_bytes,
      nnz,
      0.0,
      0.0,
      a0_empty_mem(),
      "in-place CSR input; no conversion",
      simd_match,
      simd_max,
      simd_rel,
    ),
  )

  // SELL-C-sigma: sigma=2 for all matrices; sigma=4/8 for matrices within the
  // conversion size guard (rows <= 300k and nnz <= 4M).
  let sigma_list = if rows <= 300000 && nnz <= 4000000 {
    [2, 4, 8]
  } else {
    [2]
  }
  for sigma in sigma_list {
    let (sell, conversion_ms, conversion_mem) = a0_measure_call(metrics, () => {
      @core.csr_to_sell(csr, sigma)
    })
    let padded_nnz = sell.values.length()
    let padding_ratio = if nnz > 0 {
      padded_nnz.to_double() / nnz.to_double() - 1.0
    } else {
      0.0
    }
    let sell_bytes = a0_sell_storage_bytes(sell)
    let sell_effective = sell_bytes + vector_bytes
    // scalar
    let sell_scalar_f = fn() {
      let value = @core.spmv_sell_scalar(sell, x)
      if value.length() > 0 {
        sink[0] = sink[0] + value[0]
      }
    }
    let (sell_scalar_timing, sell_scalar_mem) = a0_bench(
      metrics, sell_scalar_f, 20000.0, 5,
    )
    let sell_scalar_result = @core.spmv_sell_scalar(sell, x)
    let (sell_scalar_match, sell_scalar_max, sell_scalar_rel) = a0_compare_vectors(
      csr_result, sell_scalar_result,
    )
    formats.push(
      a0_format_json(
        "sell_scalar_sigma\{sigma}",
        if sell_scalar_result.length() == rows {
          "ok"
        } else {
          "failed"
        },
        if sell_scalar_result.length() == rows {
          ""
        } else {
          "length mismatch"
        },
        sigma,
        0,
        true,
        sell_scalar_timing,
        sell_scalar_mem,
        sell_bytes,
        sell_effective,
        padded_nnz,
        padding_ratio,
        conversion_ms,
        conversion_mem,
        "CSR->SELL conversion measured once; padded nnz includes SELL padding",
        sell_scalar_match,
        sell_scalar_max,
        sell_scalar_rel,
      ),
    )
    // SIMD
    let sell_simd_f = fn() {
      let value = @core.spmv_sell_simd(sell, x)
      if value.length() > 0 {
        sink[0] = sink[0] + value[0]
      }
    }
    let (sell_simd_timing, sell_simd_mem) = a0_bench(
      metrics, sell_simd_f, 20000.0, 5,
    )
    let sell_simd_result = @core.spmv_sell_simd(sell, x)
    let (sell_simd_match, sell_simd_max, sell_simd_rel) = a0_compare_vectors(
      csr_result, sell_simd_result,
    )
    formats.push(
      a0_format_json(
        "sell_simd_sigma\{sigma}",
        if sell_simd_result.length() == rows {
          "ok"
        } else {
          "failed"
        },
        if sell_simd_result.length() == rows {
          ""
        } else {
          "length mismatch"
        },
        sigma,
        0,
        true,
        sell_simd_timing,
        sell_simd_mem,
        sell_bytes,
        sell_effective,
        padded_nnz,
        padding_ratio,
        conversion_ms,
        conversion_mem,
        if sigma == 2 {
          "CSR->SELL conversion measured once; packed f64x2 kernel"
        } else {
          "sigma != 2 falls back to scalar path in library"
        },
        sell_simd_match,
        sell_simd_max,
        sell_simd_rel,
      ),
    )
  }

  // BSR: block_size=2 for all matrices, block_size=4 when within guard.
  let bsr_block_sizes = if rows <= 300000 && nnz <= 4000000 {
    [2, 4]
  } else {
    [2]
  }
  for block_size in bsr_block_sizes {
    let (bsr, conversion_ms, conversion_mem) = a0_measure_call(metrics, () => {
      @core.csr_to_bsr(csr, block_size)
    })
    let bsr_bytes = a0_bsr_storage_bytes(bsr)
    let bsr_effective = bsr_bytes + vector_bytes
    let block_count = bsr.blocks.length()
    let bsr_f = fn() {
      let value = a0_spmv_bsr_reference(bsr, x)
      if value.length() > 0 {
        sink[0] = sink[0] + value[0]
      }
    }
    let (bsr_timing, bsr_mem) = a0_bench(metrics, bsr_f, 20000.0, 5)
    let bsr_result = a0_spmv_bsr_reference(bsr, x)
    let expected_rows = if bsr_result.length() >= rows {
      csr_result
    } else {
      []
    }
    let (bsr_match, bsr_max, bsr_rel) = a0_compare_vectors(
      expected_rows,
      bsr_result[:rows].to_owned(),
    )
    let padded_values = block_count * block_size * block_size
    let padding_ratio = if nnz > 0 {
      padded_values.to_double() / nnz.to_double() - 1.0
    } else {
      0.0
    }
    formats.push(
      a0_format_json(
        "bsr_ref_b\{block_size}",
        if bsr_result.length() >= rows {
          "ok"
        } else {
          "failed"
        },
        if bsr_result.length() >= rows {
          ""
        } else {
          "length mismatch"
        },
        0,
        block_size,
        true,
        bsr_timing,
        bsr_mem,
        bsr_bytes,
        bsr_effective,
        padded_values,
        padding_ratio,
        conversion_ms,
        conversion_mem,
        "library exposes BSR layout conversion only; SpMV uses harness reference kernel over public BSRMatrix fields (no production API change)",
        bsr_match,
        bsr_max,
        bsr_rel,
      ),
    )
  }

  // LIL conversion + SpMV (size guard for nested per-row arrays)
  if rows <= 300000 && nnz <= 4000000 {
    let (lil, conversion_ms, conversion_mem) = a0_measure_call(metrics, () => {
      @core.csr_to_lil(csr)
    })
    let (lil_back, back_ms, back_mem) = a0_measure_call(metrics, () => {
      @core.lil_to_csr(lil)
    })
    let lil_bytes = a0_lil_storage_bytes(lil)
    let lil_effective = lil_bytes + vector_bytes
    let lil_f = fn() {
      let value = a0_spmv_lil(lil, x)
      if value.length() > 0 {
        sink[0] = sink[0] + value[0]
      }
    }
    let (lil_timing, lil_mem) = a0_bench(metrics, lil_f, 20000.0, 5)
    let lil_result = a0_spmv_lil(lil, x)
    let (lil_match, lil_max, lil_rel) = a0_compare_vectors(
      csr_result, lil_result,
    )
    let (_, _, _) = (lil_back.values.length(), back_ms, back_mem)
    formats.push(
      a0_format_json(
        "lil",
        if lil_result.length() == rows {
          "ok"
        } else {
          "failed"
        },
        if lil_result.length() == rows {
          ""
        } else {
          "length mismatch"
        },
        0,
        0,
        true,
        lil_timing,
        lil_mem,
        lil_bytes,
        lil_effective,
        nnz,
        0.0,
        conversion_ms,
        conversion_mem,
        "CSR->LIL conversion measured once; LIL->CSR round-trip time_ms=\{back_ms}",
        lil_match,
        lil_max,
        lil_rel,
      ),
    )
  } else {
    formats.push(
      a0_format_json(
        "lil",
        "skipped_size_guard",
        "LIL per-row nested arrays exceed A0 guard (rows<=300000 and nnz<=4000000); rows=\{rows}, nnz=\{nnz}",
        0,
        0,
        false,
        a0_empty_timing(),
        a0_empty_mem(),
        0L,
        0L,
        0,
        0.0,
        0.0,
        a0_empty_mem(),
        "",
        false,
        0.0,
        0.0,
      ),
    )
  }

  // DIA conversion + SpMV with bandwidth/estimated-cell guard
  let bandwidth = real_bench_bandwidth(csr)
  let (min_offset, max_offset) = a0_offdiag_diag_span(csr)
  let span = (max_offset - min_offset + 1).to_int64()
  let min_dim = if rows < cols { rows } else { cols }
  let estimated_cells = if min_dim > 0 { span * min_dim.to_int64() } else { 0L }
  if estimated_cells <= 20000000L && rows > 0 && cols > 0 {
    let (dia, conversion_ms, conversion_mem) = a0_measure_call(metrics, () => {
      @core.csr_to_dia(csr)
    })
    let (dia_back, back_ms, back_mem) = a0_measure_call(metrics, () => {
      @core.dia_to_csr(dia)
    })
    let dia_bytes = a0_dia_storage_bytes(dia)
    let dia_effective = dia_bytes + vector_bytes
    let mut dia_cells = 0
    for diagonal in dia.diagonals {
      dia_cells = dia_cells + diagonal.length()
    }
    let dia_f = fn() {
      let value = a0_spmv_dia(dia, x)
      if value.length() > 0 {
        sink[0] = sink[0] + value[0]
      }
    }
    let (dia_timing, dia_mem) = a0_bench(metrics, dia_f, 20000.0, 5)
    let dia_result = a0_spmv_dia(dia, x)
    let (dia_match, dia_max, dia_rel) = a0_compare_vectors(
      csr_result, dia_result,
    )
    let padding_ratio = if nnz > 0 {
      dia_cells.to_double() / nnz.to_double() - 1.0
    } else {
      0.0
    }
    let (_, _, _) = (dia_back.values.length(), back_ms, back_mem)
    formats.push(
      a0_format_json(
        "dia",
        if dia_result.length() == rows {
          "ok"
        } else {
          "failed"
        },
        if dia_result.length() == rows {
          ""
        } else {
          "length mismatch"
        },
        0,
        0,
        true,
        dia_timing,
        dia_mem,
        dia_bytes,
        dia_effective,
        dia_cells,
        padding_ratio,
        conversion_ms,
        conversion_mem,
        "CSR->DIA conversion measured once; DIA->CSR round-trip time_ms=\{back_ms}; bandwidth=\{bandwidth}",
        dia_match,
        dia_max,
        dia_rel,
      ),
    )
  } else {
    formats.push(
      a0_format_json(
        "dia",
        "skipped_size_guard",
        "DIA bandwidth span=\{span} x min_dim=\{min_dim} estimates \{estimated_cells} cells > 20000000 guard; bandwidth=\{bandwidth}, offsets=[\{min_offset},\{max_offset}]",
        0,
        0,
        false,
        a0_empty_timing(),
        a0_empty_mem(),
        0L,
        0L,
        0,
        0.0,
        0.0,
        a0_empty_mem(),
        "",
        false,
        0.0,
        0.0,
      ),
    )
  }

  // SIMD negative / fluctuation summary for fast lookup in the report.
  let csr_scalar_ms = scalar_timing.median_ms
  let simd_types : Array[@json.Json] = []
  let csr_simd_ms = simd_timing.median_ms
  simd_types.push(
    @json.Json::object({
      "pair": @json.Json::string("csr_scalar_vs_simd"),
      "scalar_ms": real_bench_double_json(csr_scalar_ms),
      "simd_ms": real_bench_double_json(csr_simd_ms),
      "simd_over_scalar": real_bench_double_json(
        if csr_scalar_ms > 0.0 {
          csr_simd_ms / csr_scalar_ms
        } else {
          0.0
        },
      ),
      "simd_cv_pct": real_bench_double_json(simd_timing.cv_pct),
      "scalar_cv_pct": real_bench_double_json(scalar_timing.cv_pct),
      "negative_case": @json.Json::boolean(
        csr_simd_ms > csr_scalar_ms && csr_simd_ms > 0.0,
      ),
    }),
  )
  for sigma in sigma_list {
    // Recompute lightweight summaries from already produced format entries is
    // not trivial, so record the sigma=2 pair explicitly as the main SELL pair.
    if sigma == 2 {
      let (sell_scalar, _, _) = a0_measure_call(metrics, () => {
        @core.csr_to_sell(csr, 2)
      })
      let (sell_scalar_timing, _) = a0_bench(
        metrics,
        () => {
          let value = @core.spmv_sell_scalar(sell_scalar, x)
          if value.length() > 0 {
            sink[0] = sink[0] + value[0]
          }
        },
        20000.0,
        5,
      )
      let (sell_simd_timing, _) = a0_bench(
        metrics,
        () => {
          let value = @core.spmv_sell_simd(sell_scalar, x)
          if value.length() > 0 {
            sink[0] = sink[0] + value[0]
          }
        },
        20000.0,
        5,
      )
      let scalar_ms = sell_scalar_timing.median_ms
      let simd_ms = sell_simd_timing.median_ms
      simd_types.push(
        @json.Json::object({
          "pair": @json.Json::string("sell_sigma2_scalar_vs_simd"),
          "scalar_ms": real_bench_double_json(scalar_ms),
          "simd_ms": real_bench_double_json(simd_ms),
          "simd_over_scalar": real_bench_double_json(
            if scalar_ms > 0.0 {
              simd_ms / scalar_ms
            } else {
              0.0
            },
          ),
          "simd_cv_pct": real_bench_double_json(sell_simd_timing.cv_pct),
          "scalar_cv_pct": real_bench_double_json(sell_scalar_timing.cv_pct),
          "negative_case": @json.Json::boolean(
            simd_ms > scalar_ms && simd_ms > 0.0,
          ),
        }),
      )
    }
  }
  @json.Json::object({
    "bandwidth": real_bench_int_json(bandwidth),
    "formats": @json.Json::array(formats),
    "simd_comparisons": @json.Json::array(simd_types),
    "fingerprint": real_bench_fingerprint_json(
      real_bench_fingerprint(csr_result),
    ),
  })
}

///|
fn a0_vector_kernels_json(n : Int32, metrics : A0Metrics) -> @json.Json {
  if n <= 0 {
    return @json.Json::object({ "status": @json.Json::string("not_applicable") })
  }
  let a = real_bench_vector(n)
  let b = real_bench_vector(n)
  let y = Array::make(n, 0.0)
  let sink = [0.0]
  let dot_f = fn() { sink[0] = sink[0] + a0_dot(a, b) }
  let (dot_t, dot_m) = a0_bench(metrics, dot_f, 20000.0, 5)
  let axpy_f = fn() {
    a0_axpy(0.5, a, y)
    sink[0] = sink[0] + y[0]
  }
  let (axpy_t, axpy_m) = a0_bench(metrics, axpy_f, 20000.0, 5)
  let copy_f = fn() {
    let copied = a0_vector_copy(a)
    sink[0] = sink[0] + copied[0]
  }
  let (copy_t, copy_m) = a0_bench(metrics, copy_f, 20000.0, 5)
  let norm_f = fn() { sink[0] = sink[0] + a0_dot(a, a).sqrt() }
  let (norm_t, norm_m) = a0_bench(metrics, norm_f, 20000.0, 5)
  @json.Json::object({
    "status": @json.Json::string("ok"),
    "n": real_bench_int_json(n),
    "dot": a0_case_json(dot_t, dot_m),
    "axpy": a0_case_json(axpy_t, axpy_m),
    "copy": a0_case_json(copy_t, copy_m),
    "norm": a0_case_json(norm_t, norm_m),
    "sink": real_bench_double_json(sink[0]),
  })
}
