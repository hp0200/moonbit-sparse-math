///|
/// Engine orchestration for A2 hero SpMV: SIMD/thread routing, measured
/// negative-optimization auto-fallback, aligned SELL/BSR plans and CSR chunks.

///|
fn hero_spmv_report(
  kernel : String,
  format : String,
  use_simd : Bool,
  use_parallel : Bool,
  effective_threads : Int32,
  chunk_count : Int32,
  aligned : Bool,
  deterministic : Bool,
  fallback_reason : String,
  simd_decision : String,
) -> HeroKernelReport {
  HeroKernelReport::{
    kernel,
    format,
    use_simd,
    use_parallel,
    effective_threads,
    chunk_count,
    aligned,
    deterministic,
    fallback_reason,
    simd_decision,
  }
}

///|
fn hero_autotune_choice(
  desired : Bool,
  simd_us : Double,
  scalar_us : Double,
  ratio : Double,
  context : String,
) -> (Bool, String) {
  if !desired {
    (false, "\{context}: SIMD disabled by configuration")
  } else if simd_us < 0.0 || scalar_us <= 0.0 {
    (
      false,
      "\{context}: measurement invalid (simd_us=\{simd_us}, scalar_us=\{scalar_us}); scalar fallback",
    )
  } else if simd_us <= scalar_us * ratio {
    (
      true,
      "\{context}: measured auto-tune accepted simd_us=\{simd_us} scalar_us=\{scalar_us} required_ratio=\{ratio}",
    )
  } else {
    (
      false,
      "\{context}: measured auto-tune rejected negative SIMD result simd_us=\{simd_us} scalar_us=\{scalar_us} required_ratio=\{ratio}; scalar fallback",
    )
  }
}

///|
fn hero_spmv_csr_choose_simd_measured(
  engine : HeroKernelEngine,
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  config : HeroKernelConfig,
) -> (Bool, String) {
  let rows = csr.row_ptr.length() - 1
  let nnz = csr.values.length()
  if !config.allow_simd {
    return (false, "SIMD disabled by HeroKernelConfig.allow_simd")
  }
  if nnz < config.min_simd_work {
    return (
      false,
      "CSR nnz \{nnz} below SIMD threshold \{config.min_simd_work}",
    )
  }
  let key = "spmv:csr:\{runtime_matrix_structural_fingerprint(csr)}:\{rows}x\{csr.cols}:nnz=\{nnz}"
  match engine.autotuner.lookup(key) {
    Some(entry) => return (entry.use_simd, entry.reason)
    None => ()
  }
  let avg = if rows > 0 { nnz.to_double() / rows.to_double() } else { 0.0 }
  let mut use_simd = true
  let mut reason = ""
  let mut simd_us = 0.0
  let mut scalar_us = 0.0
  let mut source = "structural"
  if nnz >= 4096 && rows > 0 {
    source = "measured"
    let y_fixed = FixedArray::make(rows, 0.0)
    let row_ptr_view = csr.row_ptr[:]
    let col_view = csr.col_indices[:]
    let val_view = csr.values[:]
    let x_view = x[:]
    let mut best_simd = -1.0
    let mut best_scalar = -1.0
    for round = 0; round < 2; round = round + 1 {
      let s = hero_measure_us(fn() {
        hero_spmv_csr_rows_simd(
          row_ptr_view, col_view, val_view, x_view, y_fixed, 0, rows,
        )
      })
      if s >= 0.0 && (best_simd < 0.0 || s < best_simd) {
        best_simd = s
      }
      let c = hero_measure_us(fn() {
        hero_spmv_csr_rows_scalar(
          row_ptr_view, col_view, val_view, x_view, y_fixed, 0, rows,
        )
      })
      if c >= 0.0 && (best_scalar < 0.0 || c < best_scalar) {
        best_scalar = c
      }
    }
    simd_us = best_simd
    scalar_us = best_scalar
    let ratio = if avg < 12.0 { 0.85 } else { 0.98 }
    let (decision, detail) = hero_autotune_choice(
      true, best_simd, best_scalar, ratio, "CSR SpMV",
    )
    use_simd = decision
    reason = detail
  } else if avg < 12.0 {
    use_simd = false
    reason = "CSR structural small-matrix heuristic: avg nnz/row=\{avg} < 12; scalar fallback"
  } else {
    reason = "CSR structural small-matrix heuristic: SIMD enabled (nnz=\{nnz} below timing threshold)"
  }
  engine.autotuner.record(HeroAutoTuneEntry::{
    key,
    format: "csr",
    use_simd,
    simd_us,
    scalar_us,
    reason,
    source,
  })
  (use_simd, reason)
}

///|
fn hero_spmv_sell_choose_simd(
  engine : HeroKernelEngine,
  sell : HeroSellMatrix,
  x : Array[Double],
  config : HeroKernelConfig,
) -> (Bool, String) {
  let avg = if sell.rows > 0 {
    sell.padded_nnz.to_double() / sell.rows.to_double()
  } else {
    0.0
  }
  if !config.allow_simd {
    return (false, "SIMD disabled by HeroKernelConfig.allow_simd")
  }
  if sell.block_count <= 0 {
    return (false, "empty SELL plan; scalar path")
  }
  if sell.padded_nnz < config.min_simd_work {
    return (
      false,
      "SELL padded_nnz \{sell.padded_nnz} below SIMD threshold \{config.min_simd_work}",
    )
  }
  let key = "spmv:sell:\{sell.fingerprint}:sigma=\{sell.sigma}:\{sell.rows}x\{sell.cols}:pnz=\{sell.padded_nnz}"
  if sell.sigma == 2 && avg < 12.0 {
    let reason = "SELL-C-sigma structural negative-SIMD guard: sigma=2 avg padded nnz/row=\{avg} < 12; scalar fallback (turon_m-like short-row regime)"
    engine.autotuner.record(HeroAutoTuneEntry::{
      key,
      format: "sell_c_sigma",
      use_simd: false,
      simd_us: 0.0,
      scalar_us: 0.0,
      reason,
      source: "structural",
    })
    return (false, reason)
  }
  match engine.autotuner.lookup(key) {
    Some(entry) => return (entry.use_simd, entry.reason)
    None => ()
  }
  let ratio = if sell.sigma == 2 && avg < 12.0 { 0.75 } else { 0.98 }
  let mut use_simd = true
  let mut reason = ""
  let mut simd_us = 0.0
  let mut scalar_us = 0.0
  let mut source = "structural"
  if sell.padded_nnz >= 4096 && sell.rows > 0 {
    source = "measured"
    let y_fixed = FixedArray::make(sell.rows, 0.0)
    let values_view = sell.values.storage[:]
    let offset = sell.values.offset
    let col_view = sell.col_indices[:]
    let slice_len_view = sell.slice_lengths[:]
    let slice_off_view = sell.slice_offsets[:]
    let row_len_view = sell.row_lengths[:]
    let perm_view = sell.row_permutation[:]
    let x_view = x[:]
    let sigma = sell.sigma
    let blocks = sell.block_count
    let mut best_simd = -1.0
    let mut best_scalar = -1.0
    for round = 0; round < 2; round = round + 1 {
      let s = hero_measure_us(fn() {
        hero_spmv_sell_blocks_simd(
          values_view, offset, sigma, col_view, slice_len_view, slice_off_view, row_len_view,
          perm_view, x_view, y_fixed, 0, blocks,
        )
      })
      if s >= 0.0 && (best_simd < 0.0 || s < best_simd) {
        best_simd = s
      }
      let c = hero_measure_us(fn() {
        hero_spmv_sell_blocks_scalar(
          values_view, offset, sigma, col_view, slice_off_view, row_len_view, perm_view,
          x_view, y_fixed, 0, blocks,
        )
      })
      if c >= 0.0 && (best_scalar < 0.0 || c < best_scalar) {
        best_scalar = c
      }
    }
    simd_us = best_simd
    scalar_us = best_scalar
    let (decision, detail) = hero_autotune_choice(
      true, best_simd, best_scalar, ratio, "SELL-C-sigma SpMV",
    )
    use_simd = decision
    reason = detail
  } else if sell.sigma == 2 && avg < 12.0 {
    use_simd = false
    reason = "SELL-C-sigma structural negative-SIMD guard: sigma=2 avg padded nnz/row=\{avg} < 12; scalar fallback"
  } else {
    reason = "SELL-C-sigma structural heuristic: SIMD enabled (padded_nnz=\{sell.padded_nnz} below timing threshold)"
  }
  engine.autotuner.record(HeroAutoTuneEntry::{
    key,
    format: "sell_c_sigma",
    use_simd,
    simd_us,
    scalar_us,
    reason,
    source,
  })
  (use_simd, reason)
}

///|
fn hero_spmv_bsr_choose_simd(
  engine : HeroKernelEngine,
  bsr : HeroBsrMatrix,
  x : Array[Double],
  config : HeroKernelConfig,
) -> (Bool, String) {
  let avg = if bsr.block_count > 0 {
    bsr.padded_nnz.to_double() / bsr.block_count.to_double()
  } else {
    0.0
  }
  if !config.allow_simd {
    return (false, "SIMD disabled by HeroKernelConfig.allow_simd")
  }
  if bsr.block_rows <= 0 {
    return (false, "empty BSR plan; scalar path")
  }
  if bsr.padded_nnz < config.min_simd_work {
    return (
      false,
      "BSR padded_nnz \{bsr.padded_nnz} below SIMD threshold \{config.min_simd_work}",
    )
  }
  let key = "spmv:bsr:\{bsr.fingerprint}:bs=\{bsr.block_size}:\{bsr.rows}x\{bsr.cols}:pnz=\{bsr.padded_nnz}"
  match engine.autotuner.lookup(key) {
    Some(entry) => return (entry.use_simd, entry.reason)
    None => ()
  }
  let mut use_simd = true
  let mut reason = ""
  let mut simd_us = 0.0
  let mut scalar_us = 0.0
  let mut source = "structural"
  if bsr.padded_nnz >= 4096 {
    source = "measured"
    let y_fixed = FixedArray::make(bsr.rows, 0.0)
    let values_view = bsr.values.storage[:]
    let offset = bsr.values.offset
    let brp_view = bsr.block_row_ptr[:]
    let bci_view = bsr.block_col_indices[:]
    let x_view = x[:]
    let bs = bsr.block_size
    let cols = bsr.cols
    let rows = bsr.rows
    let block_rows = bsr.block_rows
    let mut best_simd = -1.0
    let mut best_scalar = -1.0
    for round = 0; round < 2; round = round + 1 {
      let s = hero_measure_us(fn() {
        hero_spmv_bsr_blocks_simd(
          brp_view, bci_view, values_view, offset, bs, cols, rows, x_view, y_fixed,
          0, block_rows,
        )
      })
      if s >= 0.0 && (best_simd < 0.0 || s < best_simd) {
        best_simd = s
      }
      let c = hero_measure_us(fn() {
        hero_spmv_bsr_blocks_scalar(
          brp_view, bci_view, values_view, offset, bs, cols, rows, x_view, y_fixed,
          0, block_rows,
        )
      })
      if c >= 0.0 && (best_scalar < 0.0 || c < best_scalar) {
        best_scalar = c
      }
    }
    simd_us = best_simd
    scalar_us = best_scalar
    let (decision, detail) = hero_autotune_choice(
      true, best_simd, best_scalar, 0.98, "BSR SpMV",
    )
    use_simd = decision
    reason = detail
  } else if bsr.block_size == 2 && avg < 12.0 {
    use_simd = false
    reason = "BSR structural small-block heuristic: block_size=2 avg block values=\{avg} < 12; scalar fallback"
  } else {
    reason = "BSR structural heuristic: SIMD enabled (padded_nnz=\{bsr.padded_nnz} below timing threshold)"
  }
  engine.autotuner.record(HeroAutoTuneEntry::{
    key,
    format: "bsr",
    use_simd,
    simd_us,
    scalar_us,
    reason,
    source,
  })
  (use_simd, reason)
}

///|
pub fn HeroKernelEngine::spmv_csr(
  self : HeroKernelEngine,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  match hero_xy_valid(a, x) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let rows = a.row_ptr.length() - 1
  let nnz = a.values.length()
  let config = self.config
  if rows == 0 {
    return Ok(HeroKernelResult::{
      value: [],
      report: hero_spmv_report(
        "spmv_csr_empty",
        "csr_chunk",
        false,
        false,
        1,
        0,
        false,
        config.deterministic,
        "",
        "empty matrix",
      ),
    })
  }
  let (use_simd, simd_decision) = hero_spmv_csr_choose_simd_measured(
    self, a, x, config,
  )
  let fallback = if !use_simd { "SIMD fallback: \{simd_decision}" } else { "" }
  let threads = if config.allow_parallel {
    parallel_effective_threads(
      nnz.to_int64(),
      config.min_parallel_work,
      config.threads,
    )
  } else {
    1
  }
  if threads > 1 && rows > 1 {
    let requested_chunks = threads * 4
    let starts = runtime_balanced_chunk_starts(
      a.row_ptr[:],
      rows,
      requested_chunks,
      1,
    )
    let n_chunks = starts.length() - 1
    if n_chunks > 1 {
      let y = Array::make(rows, 0.0)
      let status = Array::make(n_chunks, 0)
      let cb = if use_simd {
        hero_spmv_csr_callback_simd()
      } else {
        hero_spmv_csr_callback_scalar()
      }
      let effective = native_pool_run_spmv_csr(
        threads,
        n_chunks,
        starts,
        a.row_ptr,
        a.col_indices,
        a.values,
        x,
        y,
        status,
        cb,
      )
      if !hero_status_all_clear(status, n_chunks) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      return Ok(HeroKernelResult::{
        value: y,
        report: hero_spmv_report(
          if use_simd {
            "spmv_csr_simd_parallel"
          } else {
            "spmv_csr_scalar_parallel"
          },
          "csr_chunk",
          use_simd,
          effective > 1,
          effective,
          n_chunks,
          false,
          config.deterministic,
          fallback,
          simd_decision,
        ),
      })
    }
  }
  let y_fixed = FixedArray::make(rows, 0.0)
  let ok = if use_simd {
    hero_spmv_csr_rows_simd(
      a.row_ptr[:],
      a.col_indices[:],
      a.values[:],
      x[:],
      y_fixed,
      0,
      rows,
    )
  } else {
    hero_spmv_csr_rows_scalar(
      a.row_ptr[:],
      a.col_indices[:],
      a.values[:],
      x[:],
      y_fixed,
      0,
      rows,
    )
  }
  if !ok {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut serial_reason = fallback
  if threads <= 1 && config.allow_parallel {
    let serial_note = "serial path (below parallel threshold or 1 thread)"
    serial_reason = if serial_reason == "" {
      serial_note
    } else {
      "\{serial_reason}; \{serial_note}"
    }
  }
  let y = hero_array_f64_prefix_copy(y_fixed, rows)
  Ok(HeroKernelResult::{
    value: y,
    report: hero_spmv_report(
      if use_simd {
        "spmv_csr_simd_serial"
      } else {
        "spmv_csr_scalar_serial"
      },
      "csr_chunk",
      use_simd,
      false,
      1,
      1,
      false,
      config.deterministic,
      serial_reason,
      simd_decision,
    ),
  })
}

///|
pub fn HeroKernelEngine::spmv_sell(
  self : HeroKernelEngine,
  sell : HeroSellMatrix,
  x : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  if x.length() != sell.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(x) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let config = self.config
  if sell.rows == 0 || sell.block_count == 0 {
    return Ok(HeroKernelResult::{
      value: [],
      report: hero_spmv_report(
        "spmv_sell_empty",
        "sell_c_sigma",
        false,
        false,
        1,
        0,
        sell.address_aligned,
        config.deterministic,
        "",
        "empty SELL plan",
      ),
    })
  }
  let (use_simd, simd_decision) = hero_spmv_sell_choose_simd(
    self, sell, x, config,
  )
  let fallback = if !use_simd { "SIMD fallback: \{simd_decision}" } else { "" }
  let threads = if config.allow_parallel {
    parallel_effective_threads(
      sell.padded_nnz.to_int64(),
      config.min_parallel_work,
      config.threads,
    )
  } else {
    1
  }
  if threads > 1 && sell.block_count > 1 {
    let starts = runtime_balanced_chunk_starts(
      sell.slice_offsets[:],
      sell.block_count,
      threads * 4,
      1,
    )
    let n_chunks = starts.length() - 1
    if n_chunks > 1 {
      let y = Array::make(sell.rows, 0.0)
      let status = Array::make(n_chunks, 0)
      let cb = if use_simd {
        hero_spmv_sell_callback_simd()
      } else {
        hero_spmv_sell_callback_scalar()
      }
      let effective = native_pool_run_spmv_sell(
        threads,
        n_chunks,
        starts,
        sell.values.storage,
        sell.values.offset,
        sell.sigma,
        sell.col_indices,
        sell.slice_lengths,
        sell.slice_offsets,
        sell.row_lengths,
        sell.row_permutation,
        x,
        y,
        status,
        cb,
      )
      if !hero_status_all_clear(status, n_chunks) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      return Ok(HeroKernelResult::{
        value: y,
        report: hero_spmv_report(
          if use_simd {
            "spmv_sell_simd_parallel"
          } else {
            "spmv_sell_scalar_parallel"
          },
          "sell_c_sigma",
          use_simd,
          effective > 1,
          effective,
          n_chunks,
          sell.address_aligned,
          config.deterministic,
          fallback,
          simd_decision,
        ),
      })
    }
  }
  let y_fixed = FixedArray::make(sell.rows, 0.0)
  let ok = if use_simd {
    hero_spmv_sell_blocks_simd(
      sell.values.storage[:],
      sell.values.offset,
      sell.sigma,
      sell.col_indices[:],
      sell.slice_lengths[:],
      sell.slice_offsets[:],
      sell.row_lengths[:],
      sell.row_permutation[:],
      x[:],
      y_fixed,
      0,
      sell.block_count,
    )
  } else {
    hero_spmv_sell_blocks_scalar(
      sell.values.storage[:],
      sell.values.offset,
      sell.sigma,
      sell.col_indices[:],
      sell.slice_offsets[:],
      sell.row_lengths[:],
      sell.row_permutation[:],
      x[:],
      y_fixed,
      0,
      sell.block_count,
    )
  }
  if !ok {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let y = hero_array_f64_prefix_copy(y_fixed, sell.rows)
  let mut serial_reason = fallback
  if threads <= 1 && config.allow_parallel {
    let note = "serial path (below parallel threshold or 1 thread)"
    serial_reason = if serial_reason == "" {
      note
    } else {
      "\{serial_reason}; \{note}"
    }
  }
  Ok(HeroKernelResult::{
    value: y,
    report: hero_spmv_report(
      if use_simd {
        "spmv_sell_simd_serial"
      } else {
        "spmv_sell_scalar_serial"
      },
      "sell_c_sigma",
      use_simd,
      false,
      1,
      1,
      sell.address_aligned,
      config.deterministic,
      serial_reason,
      simd_decision,
    ),
  })
}

///|
pub fn HeroKernelEngine::spmv_bsr(
  self : HeroKernelEngine,
  bsr : HeroBsrMatrix,
  x : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  if x.length() != bsr.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(x) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let config = self.config
  if bsr.rows == 0 || bsr.block_rows == 0 {
    return Ok(HeroKernelResult::{
      value: [],
      report: hero_spmv_report(
        "spmv_bsr_empty",
        "bsr_aligned",
        false,
        false,
        1,
        0,
        bsr.address_aligned,
        config.deterministic,
        "",
        "empty BSR plan",
      ),
    })
  }
  let (use_simd, simd_decision) = hero_spmv_bsr_choose_simd(
    self, bsr, x, config,
  )
  let fallback = if !use_simd { "SIMD fallback: \{simd_decision}" } else { "" }
  let threads = if config.allow_parallel {
    parallel_effective_threads(
      bsr.padded_nnz.to_int64(),
      config.min_parallel_work,
      config.threads,
    )
  } else {
    1
  }
  if threads > 1 && bsr.block_rows > 1 {
    let starts = runtime_balanced_chunk_starts(
      bsr.block_row_ptr[:],
      bsr.block_rows,
      threads * 4,
      1,
    )
    let n_chunks = starts.length() - 1
    if n_chunks > 1 {
      let y = Array::make(bsr.rows, 0.0)
      let status = Array::make(n_chunks, 0)
      let cb = if use_simd {
        hero_spmv_bsr_callback_simd()
      } else {
        hero_spmv_bsr_callback_scalar()
      }
      let effective = native_pool_run_spmv_bsr(
        threads,
        n_chunks,
        starts,
        bsr.block_row_ptr,
        bsr.block_col_indices,
        bsr.values.storage,
        bsr.values.offset,
        bsr.block_size,
        bsr.cols,
        bsr.rows,
        x,
        y,
        status,
        cb,
      )
      if !hero_status_all_clear(status, n_chunks) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      return Ok(HeroKernelResult::{
        value: y,
        report: hero_spmv_report(
          if use_simd {
            "spmv_bsr_simd_parallel"
          } else {
            "spmv_bsr_scalar_parallel"
          },
          "bsr_aligned",
          use_simd,
          effective > 1,
          effective,
          n_chunks,
          bsr.address_aligned,
          config.deterministic,
          fallback,
          simd_decision,
        ),
      })
    }
  }
  let y_fixed = FixedArray::make(bsr.rows, 0.0)
  let ok = if use_simd {
    hero_spmv_bsr_blocks_simd(
      bsr.block_row_ptr[:],
      bsr.block_col_indices[:],
      bsr.values.storage[:],
      bsr.values.offset,
      bsr.block_size,
      bsr.cols,
      bsr.rows,
      x[:],
      y_fixed,
      0,
      bsr.block_rows,
    )
  } else {
    hero_spmv_bsr_blocks_scalar(
      bsr.block_row_ptr[:],
      bsr.block_col_indices[:],
      bsr.values.storage[:],
      bsr.values.offset,
      bsr.block_size,
      bsr.cols,
      bsr.rows,
      x[:],
      y_fixed,
      0,
      bsr.block_rows,
    )
  }
  if !ok {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let y = hero_array_f64_prefix_copy(y_fixed, bsr.rows)
  let mut serial_reason = fallback
  if threads <= 1 && config.allow_parallel {
    let note = "serial path (below parallel threshold or 1 thread)"
    serial_reason = if serial_reason == "" {
      note
    } else {
      "\{serial_reason}; \{note}"
    }
  }
  Ok(HeroKernelResult::{
    value: y,
    report: hero_spmv_report(
      if use_simd {
        "spmv_bsr_simd_serial"
      } else {
        "spmv_bsr_scalar_serial"
      },
      "bsr_aligned",
      use_simd,
      false,
      1,
      1,
      bsr.address_aligned,
      config.deterministic,
      serial_reason,
      simd_decision,
    ),
  })
}

///|
pub fn HeroKernelEngine::spmv_bsr_csr(
  self : HeroKernelEngine,
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  block_size : Int32,
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  match hero_xy_valid(csr, x) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let fingerprint = hero_csr_content_fingerprint(csr)
  let key = "\{fingerprint}:bs=\{block_size}"
  let bsr = match self.bsr_cache.get(key) {
    Some(cached) => cached
    None => {
      let built = match HeroBsrMatrix::from_csr(csr, block_size) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      self.bsr_cache.set(key, built)
      built
    }
  }
  self.spmv_bsr(bsr, x)
}

///|
pub(all) enum HeroSpmvFormat {
  Auto
  SellCsr
  BsrAligned
  CsrChunk
}

///|
pub fn HeroKernelEngine::spmv_with_format(
  self : HeroKernelEngine,
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  format : HeroSpmvFormat,
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  match hero_xy_valid(csr, x) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match format {
    CsrChunk => self.spmv_csr(csr, x)
    BsrAligned => self.spmv_bsr_csr(csr, x, 2)
    SellCsr => {
      let rows = csr.row_ptr.length() - 1
      let nnz = csr.values.length()
      if rows == 0 {
        return self.spmv_csr(csr, x)
      }
      let average = nnz.to_double() / rows.to_double()
      let sigma = if average >= 16.0 { 4 } else { 2 }
      let fingerprint = hero_csr_content_fingerprint(csr)
      let key = "\{fingerprint}:sigma=\{sigma}"
      let sell = match self.sell_cache.get(key) {
        Some(cached) => cached
        None => {
          let built = match HeroSellMatrix::from_csr(csr, sigma) {
            Ok(value) => value
            Err(error) => return Err(error)
          }
          self.sell_cache.set(key, built)
          built
        }
      }
      self.spmv_sell(sell, x)
    }
    Auto => {
      let rows = csr.row_ptr.length() - 1
      let nnz = csr.values.length()
      if rows == 0 {
        return self.spmv_csr(csr, x)
      }
      let average = nnz.to_double() / rows.to_double()
      let sigma = if average >= 16.0 { 4 } else { 2 }
      let fingerprint = hero_csr_content_fingerprint(csr)
      let key = "\{fingerprint}:sigma=\{sigma}"
      let sell = match self.sell_cache.get(key) {
        Some(cached) => cached
        None => {
          let built = match HeroSellMatrix::from_csr(csr, sigma) {
            Ok(value) => value
            Err(error) => return Err(error)
          }
          self.sell_cache.set(key, built)
          built
        }
      }
      let padding_ratio = if nnz > 0 {
        sell.padded_nnz.to_double() / nnz.to_double()
      } else {
        1.0
      }
      if nnz > 0 && sell.padded_nnz.to_int64() > nnz.to_int64() * 3L {
        let csr_result = match self.spmv_csr(csr, x) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        let report = csr_result.report
        return Ok(HeroKernelResult::{
          value: csr_result.value,
          report: hero_spmv_report(
            "spmv_csr_padding_fallback",
            "csr_chunk",
            report.use_simd,
            report.use_parallel,
            report.effective_threads,
            report.chunk_count,
            report.aligned,
            report.deterministic,
            "SELL padding ratio \{padding_ratio} exceeds 3.0; CSR chunk compatibility path",
            report.simd_decision,
          ),
        })
      }
      self.spmv_sell(sell, x)
    }
  }
}

///|
pub fn HeroKernelEngine::spmv_auto(
  self : HeroKernelEngine,
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  self.spmv_with_format(csr, x, Auto)
}

///|
pub fn hero_spmv_csr(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  HeroKernelEngine::new().spmv_csr(csr, x)
}

///|
pub fn hero_spmv_sell(
  sell : HeroSellMatrix,
  x : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  HeroKernelEngine::new().spmv_sell(sell, x)
}

///|
pub fn hero_spmv_bsr(
  bsr : HeroBsrMatrix,
  x : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  HeroKernelEngine::new().spmv_bsr(bsr, x)
}

///|
pub fn hero_spmv_bsr_csr(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  block_size : Int32,
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  HeroKernelEngine::new().spmv_bsr_csr(csr, x, block_size)
}

///|
pub fn hero_spmv_auto(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  HeroKernelEngine::new().spmv_auto(csr, x)
}
