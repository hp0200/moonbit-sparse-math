///|
/// A2 two-phase SpGEMM: symbolic pattern from `SymbolicPlan` cache and numeric
/// phase with workspace-reused accumulators/bitmaps, preallocated scratch and
/// single exact-size result allocation (no repeated push growth).

///|
fn hero_spgemm_rows_serial(
  a_row_ptr : Array[Int32],
  a_col_indices : Array[Int32],
  a_values : Array[Double],
  b_row_ptr : Array[Int32],
  b_col_indices : Array[Int32],
  b_values : Array[Double],
  pattern_row_ptr : Array[Int32],
  pattern_col_indices : Array[Int32],
  acc : Array[Double],
  touched : Array[UInt64],
  scratch : Array[Double],
  b_cols : Int32,
  start_row : Int32,
  end_row : Int32,
) -> Bool {
  let words = (b_cols + 63) / 64
  let mut finite = true
  for row = start_row; row < end_row; row = row + 1 {
    let a_start = a_row_ptr.unsafe_get(row)
    let a_end = a_row_ptr.unsafe_get(row + 1)
    for a_pos = a_start; a_pos < a_end; a_pos = a_pos + 1 {
      let b_row = a_col_indices.unsafe_get(a_pos)
      let a_value = a_values.unsafe_get(a_pos)
      let b_start = b_row_ptr.unsafe_get(b_row)
      let b_end = b_row_ptr.unsafe_get(b_row + 1)
      for b_pos = b_start; b_pos < b_end; b_pos = b_pos + 1 {
        let b_col = b_col_indices.unsafe_get(b_pos)
        let word = b_col >> 6
        let bit = 1UL << (b_col & 63)
        if (touched.unsafe_get(word) & bit) == 0UL {
          touched.unsafe_set(word, touched.unsafe_get(word) | bit)
          acc.unsafe_set(b_col, a_value * b_values.unsafe_get(b_pos))
        } else {
          acc.unsafe_set(
            b_col,
            acc.unsafe_get(b_col) + a_value * b_values.unsafe_get(b_pos),
          )
        }
      }
    }
    let pat_start = pattern_row_ptr.unsafe_get(row)
    let pat_end = pattern_row_ptr.unsafe_get(row + 1)
    for pat_pos = pat_start; pat_pos < pat_end; pat_pos = pat_pos + 1 {
      let col = pattern_col_indices.unsafe_get(pat_pos)
      let value = acc.unsafe_get(col)
      scratch.unsafe_set(pat_pos, value)
      if !runtime_is_finite(value) {
        finite = false
      }
      let word = col >> 6
      if word >= 0 && word < words {
        touched.unsafe_set(word, 0UL)
      }
    }
  }
  finite
}

///|
fn hero_spgemm_rows_fixed(
  a_row_ptr : ArrayView[Int32],
  a_col_indices : ArrayView[Int32],
  a_values : ArrayView[Double],
  b_row_ptr : ArrayView[Int32],
  b_col_indices : ArrayView[Int32],
  b_values : ArrayView[Double],
  pattern_row_ptr : ArrayView[Int32],
  pattern_col_indices : ArrayView[Int32],
  acc : FixedArray[Double],
  touched : FixedArray[UInt64],
  scratch : FixedArray[Double],
  b_cols : Int32,
  worker : Int32,
  start_row : Int32,
  end_row : Int32,
) -> Bool {
  let words = (b_cols + 63) / 64
  let acc_base = worker * b_cols
  let touched_base = worker * words
  let mut finite = true
  for row = start_row; row < end_row; row = row + 1 {
    let a_start = a_row_ptr.unsafe_get(row)
    let a_end = a_row_ptr.unsafe_get(row + 1)
    for a_pos = a_start; a_pos < a_end; a_pos = a_pos + 1 {
      let b_row = a_col_indices.unsafe_get(a_pos)
      let a_value = a_values.unsafe_get(a_pos)
      let b_start = b_row_ptr.unsafe_get(b_row)
      let b_end = b_row_ptr.unsafe_get(b_row + 1)
      for b_pos = b_start; b_pos < b_end; b_pos = b_pos + 1 {
        let b_col = b_col_indices.unsafe_get(b_pos)
        let word = b_col >> 6
        let bit = 1UL << (b_col & 63)
        let tpos = touched_base + word
        if (touched.unsafe_get(tpos) & bit) == 0UL {
          touched.unsafe_set(tpos, touched.unsafe_get(tpos) | bit)
          acc.unsafe_set(acc_base + b_col, a_value * b_values.unsafe_get(b_pos))
        } else {
          acc.unsafe_set(
            acc_base + b_col,
            acc.unsafe_get(acc_base + b_col) +
            a_value * b_values.unsafe_get(b_pos),
          )
        }
      }
    }
    let pat_start = pattern_row_ptr.unsafe_get(row)
    let pat_end = pattern_row_ptr.unsafe_get(row + 1)
    for pat_pos = pat_start; pat_pos < pat_end; pat_pos = pat_pos + 1 {
      let col = pattern_col_indices.unsafe_get(pat_pos)
      let value = acc.unsafe_get(acc_base + col)
      scratch.unsafe_set(pat_pos, value)
      if !runtime_is_finite(value) {
        finite = false
      }
      let word = col >> 6
      if word >= 0 && word < words {
        touched.unsafe_set(touched_base + word, 0UL)
      }
    }
  }
  finite
}

///|
fn hero_spgemm_callback() -> FuncRef[
  (
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    FixedArray[UInt64],
    FixedArray[Double],
    FixedArray[Int32],
  ) -> Unit,
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start_row : Int32,
    end_row : Int32,
    a_row_ptr : FixedArray[Int32],
    a_col_indices : FixedArray[Int32],
    a_values : FixedArray[Double],
    a_cols : Int32,
    b_row_ptr : FixedArray[Int32],
    b_col_indices : FixedArray[Int32],
    b_values : FixedArray[Double],
    b_cols : Int32,
    pattern_row_ptr : FixedArray[Int32],
    pattern_col_indices : FixedArray[Int32],
    acc_flat : FixedArray[Double],
    touched_flat : FixedArray[UInt64],
    scratch_values : FixedArray[Double],
    status : FixedArray[Int32],
  ) {
    let _ = a_cols
    let ok = hero_spgemm_rows_fixed(
      a_row_ptr[:],
      a_col_indices[:],
      a_values[:],
      b_row_ptr[:],
      b_col_indices[:],
      b_values[:],
      pattern_row_ptr[:],
      pattern_col_indices[:],
      acc_flat,
      touched_flat,
      scratch_values,
      b_cols,
      worker,
      start_row,
      end_row,
    )
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}

///|
fn hero_spgemm_symbolic_report(cached : String) -> HeroKernelReport {
  HeroKernelReport::{
    kernel: "spgemm_symbolic",
    format: "symbolic_plan",
    use_simd: false,
    use_parallel: false,
    effective_threads: 1,
    chunk_count: 0,
    aligned: false,
    deterministic: true,
    fallback_reason: "",
    simd_decision: cached,
  }
}

///|
pub fn HeroKernelEngine::spgemm_symbolic(
  self : HeroKernelEngine,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[HeroKernelResult[SpgemmSymbolicPattern], @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match runtime_validate_csr(b) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let a_rows = a.row_ptr.length() - 1
  let b_rows = b.row_ptr.length() - 1
  if a_rows > 0 && a.cols != b_rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let before = self.symbolic_plan.stats()
  let pattern = match self.symbolic_plan.spgemm_pattern(a, b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let after = self.symbolic_plan.stats()
  let cache_note = if after.hits > before.hits {
    "SymbolicPlan cache hit; pattern reused"
  } else {
    "SymbolicPlan cache miss; symbolic pattern computed and stored"
  }
  Ok(HeroKernelResult::{
    value: pattern,
    report: hero_spgemm_symbolic_report(cache_note),
  })
}

///|
pub fn HeroKernelEngine::spgemm_numeric(
  self : HeroKernelEngine,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[HeroKernelResult[@core.SparseMatrix[Double]], @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match runtime_validate_csr(b) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let a_rows = a.row_ptr.length() - 1
  let b_rows = b.row_ptr.length() - 1
  if a_rows > 0 && a.cols != b_rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let b_cols = b.cols
  let config = self.config
  if a_rows == 0 {
    return Ok(HeroKernelResult::{
      value: @core.SparseMatrix::{
        values: [],
        col_indices: [],
        row_ptr: [0],
        cols: b_cols,
      },
      report: HeroKernelReport::{
        kernel: "spgemm_numeric_empty",
        format: "two_phase_spgemm",
        use_simd: false,
        use_parallel: false,
        effective_threads: 1,
        chunk_count: 0,
        aligned: true,
        deterministic: true,
        fallback_reason: "",
        simd_decision: "empty output; symbolic/numeric skipped",
      },
    })
  }
  if b_cols == 0 || a.values.length() == 0 {
    return Ok(HeroKernelResult::{
      value: @core.SparseMatrix::{
        values: [],
        col_indices: [],
        row_ptr: Array::make(a_rows + 1, 0),
        cols: b_cols,
      },
      report: HeroKernelReport::{
        kernel: "spgemm_numeric_zero",
        format: "two_phase_spgemm",
        use_simd: false,
        use_parallel: false,
        effective_threads: 1,
        chunk_count: 0,
        aligned: true,
        deterministic: true,
        fallback_reason: "",
        simd_decision: "no structural products; symbolic plan checked",
      },
    })
  }
  let before = self.symbolic_plan.stats()
  let pattern = match self.symbolic_plan.spgemm_pattern(a, b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let after = self.symbolic_plan.stats()
  let cache_note = if after.hits > before.hits {
    "SymbolicPlan cache hit"
  } else {
    "SymbolicPlan cache miss"
  }
  let pattern_row_ptr = pattern.row_ptr
  let pattern_col_indices = pattern.col_indices
  let pattern_nnz = pattern.nnz
  let work = a.values.length().to_int64() +
    b.values.length().to_int64() +
    pattern_nnz.to_int64()
  let threads = if config.allow_parallel {
    parallel_effective_threads(work, config.min_parallel_work, config.threads)
  } else {
    1
  }
  let mut effective = 1
  let mut chunk_count = 1
  let mut used_parallel = false
  let mut fallback_reason = ""
  let words = (b_cols + 63) / 64
  let scratch = match
    self.workspace.temp_doubles("hero.spgemm.scratch", pattern_nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if threads > 1 && a_rows > 1 {
    let starts = runtime_balanced_chunk_starts(
      a.row_ptr[:],
      a_rows,
      threads * 4,
      1,
    )
    let n_chunks = starts.length() - 1
    if n_chunks > 1 {
      let acc_flat = match
        self.workspace.temp_doubles("hero.spgemm.worker_acc", threads * b_cols) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let touched_flat = match
        self.workspace.temp_words("hero.spgemm.worker_touched", threads * words) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      for i = 0; i < threads * words; i = i + 1 {
        touched_flat.unsafe_set(i, 0UL)
      }
      let status = Array::make(n_chunks, 0)
      let cb = hero_spgemm_callback()
      effective = native_pool_run_spgemm_rows(
        threads,
        n_chunks,
        starts,
        a.row_ptr,
        a.col_indices,
        a.values,
        a.cols,
        b.row_ptr,
        b.col_indices,
        b.values,
        b_cols,
        pattern_row_ptr,
        pattern_col_indices,
        acc_flat,
        touched_flat,
        scratch,
        status,
        cb,
      )
      if !hero_status_all_clear(status, n_chunks) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      used_parallel = effective > 1
      chunk_count = n_chunks
    }
  }
  if !used_parallel {
    let acc = match self.workspace.temp_doubles("hero.spgemm.acc", b_cols) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let touched = match
      self.workspace.temp_words("hero.spgemm.touched", words) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    for i = 0; i < words; i = i + 1 {
      touched.unsafe_set(i, 0UL)
    }
    let ok = hero_spgemm_rows_serial(
      a.row_ptr,
      a.col_indices,
      a.values,
      b.row_ptr,
      b.col_indices,
      b.values,
      pattern_row_ptr,
      pattern_col_indices,
      acc,
      touched,
      scratch,
      b_cols,
      0,
      a_rows,
    )
    if !ok {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    effective = 1
    chunk_count = 1
    fallback_reason = "native parallel path not selected (threads=1, below threshold, or non-native target); workspace-backed serial numeric phase"
  }
  let result_row_ptr = Array::make(a_rows + 1, 0)
  for row = 0; row < a_rows; row = row + 1 {
    let start = pattern_row_ptr.unsafe_get(row)
    let end = pattern_row_ptr.unsafe_get(row + 1)
    let mut count = 0
    for pos = start; pos < end; pos = pos + 1 {
      if scratch.unsafe_get(pos) != 0.0 {
        count = count + 1
      }
    }
    result_row_ptr.unsafe_set(row + 1, result_row_ptr.unsafe_get(row) + count)
  }
  let total = result_row_ptr.unsafe_get(a_rows)
  let result_values = Array::make(total, 0.0)
  let result_cols = Array::make(total, 0)
  let mut cursor = 0
  for row = 0; row < a_rows; row = row + 1 {
    let start = pattern_row_ptr.unsafe_get(row)
    let end = pattern_row_ptr.unsafe_get(row + 1)
    for pos = start; pos < end; pos = pos + 1 {
      let value = scratch.unsafe_get(pos)
      if value != 0.0 {
        if !runtime_is_finite(value) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        result_values.unsafe_set(cursor, value)
        result_cols.unsafe_set(cursor, pattern_col_indices.unsafe_get(pos))
        cursor = cursor + 1
      }
    }
  }
  Ok(HeroKernelResult::{
    value: @core.SparseMatrix::{
      values: result_values,
      col_indices: result_cols,
      row_ptr: result_row_ptr,
      cols: b_cols,
    },
    report: HeroKernelReport::{
      kernel: if used_parallel {
        "spgemm_numeric_parallel"
      } else {
        "spgemm_numeric_serial"
      },
      format: "two_phase_spgemm",
      use_simd: false,
      use_parallel: used_parallel,
      effective_threads: effective,
      chunk_count,
      aligned: true,
      deterministic: true,
      fallback_reason,
      simd_decision: "\{cache_note}; workspace-reused accumulators and touched bitmap; exact-size single result allocation",
    },
  })
}

///|
pub fn hero_spgemm_symbolic(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[HeroKernelResult[SpgemmSymbolicPattern], @core.SparseError] {
  HeroKernelEngine::new().spgemm_symbolic(a, b)
}

///|
pub fn hero_spgemm_numeric(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[HeroKernelResult[@core.SparseMatrix[Double]], @core.SparseError] {
  HeroKernelEngine::new().spgemm_numeric(a, b)
}
