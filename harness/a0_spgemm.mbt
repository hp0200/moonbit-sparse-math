///|
fn a0_spgemm_predicted_cost(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Int64 {
  let rows = a.row_ptr.length() - 1
  let b_rows = b.row_ptr.length() - 1
  let mut cost = 0L
  for row = 0; row < rows; row = row + 1 {
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      let b_row = a.col_indices[position]
      if b_row >= 0 && b_row < b_rows {
        cost = cost + (b.row_ptr[b_row + 1] - b.row_ptr[b_row]).to_int64()
      }
    }
  }
  cost
}

///|
fn a0_spgemm_symbolic_count(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Int32 {
  let a_rows = a.row_ptr.length() - 1
  let b_cols = b.cols
  let touched = Array::make((b_cols + 63) / 64, 0UL)
  let mut total = 0
  for a_row = 0; a_row < a_rows; a_row = a_row + 1 {
    for a_pos = a.row_ptr[a_row]
        a_pos < a.row_ptr[a_row + 1]
        a_pos = a_pos + 1 {
      let b_row = a.col_indices[a_pos]
      for b_pos = b.row_ptr[b_row]
          b_pos < b.row_ptr[b_row + 1]
          b_pos = b_pos + 1 {
        let b_col = b.col_indices[b_pos]
        let word = b_col >> 6
        touched[word] = touched[word] | (1UL << (b_col & 63))
      }
    }
    for word = 0; word < touched.length(); word = word + 1 {
      let mut bits = touched[word]
      if bits != 0UL {
        while bits != 0UL {
          total = total + 1
          bits = bits & (bits - 1UL)
        }
        touched[word] = 0UL
      }
    }
  }
  total
}

///|
fn a0_spgemm_symbolic_probe(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
  metrics : A0Metrics,
) -> @json.Json {
  let sink = [0.0]
  let f = fn() {
    sink[0] = sink[0] + a0_spgemm_symbolic_count(a, b).to_double()
  }
  let (timing, mem) = a0_bench(metrics, f, 20000.0, 3)
  let count = a0_spgemm_symbolic_count(a, b)
  @json.Json::object({
    "pattern_nnz_upper_bound": real_bench_int_json(count),
    "timing": a0_timing_json(timing),
    "memory": a0_mem_json(mem),
    "note": @json.Json::string(
      "Harness-side structural pass mirrors the production dense-bitmap touched pattern traversal (no value arithmetic); production matmul fuses this pass with numeric accumulation.",
    ),
  })
}

///|
fn a0_spgemm_preallocation_probe(
  cols : Int32,
  metrics : A0Metrics,
) -> @json.Json {
  let (_, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    let acc = Array::make(cols, 0.0)
    let touched = Array::make((cols + 63) / 64, 0UL)
    if cols > 0 {
      acc[0] = 1.0
      touched[0] = 1UL
    }
    acc.length() + touched.length()
  })
  @json.Json::object({
    "cols": real_bench_int_json(cols),
    "accumulator_dense_bytes_analytic": real_bench_int64_json(
      cols.to_int64() * 8L,
    ),
    "touched_bitmap_bytes_analytic": real_bench_int64_json(
      ((cols + 63) / 64).to_int64() * 8L,
    ),
    "time_ms": real_bench_double_json(elapsed_ms),
    "memory": a0_mem_json(mem),
    "note": @json.Json::string(
      "Dense accumulator + touched bitmap allocation pattern used by src/ops/spgemm.mbt matmul; production uses bitmap compaction, not hashing or explicit sorting.",
    ),
  })
}

///|
fn a0_spgemm_json(
  csr : @core.SparseMatrix[Double],
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  let cols = csr.cols
  let square = rows == cols
  let (b, transpose_ms, transpose_mem) = if square {
    (csr, 0.0, a0_empty_mem())
  } else {
    let (value, ms, mem) = a0_measure_call(metrics, () => @core.transpose(csr))
    (value, ms, mem)
  }
  let predicted_cost = a0_spgemm_predicted_cost(csr, b)
  let bitmap_words = ((b.cols + 63) / 64).to_int64()
  let bitmap_scan_work = rows.to_int64() * bitmap_words
  let input_nnz_a = csr.values.length()
  let input_nnz_b = b.values.length()
  let limit = 150000000L
  let bitmap_scan_limit = 1500000000L
  if predicted_cost > limit || bitmap_scan_work > bitmap_scan_limit {
    return @json.Json::object({
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "SpGEMM A0 guard: predicted multiply-add cost \{predicted_cost} (limit 150000000) or dense touched-bitmap cleanup scan rows*ceil(cols/64)=\{bitmap_scan_work} (limit 1500000000); production matmul scans all touched bitmap words per output row, which is quadratic in cols/64 for large matrices (G3_circuit n=1585478 would scan ~3.9e13 words)",
      ),
      "rows": real_bench_int_json(rows),
      "cols": real_bench_int_json(cols),
      "input_nnz_a": real_bench_int_json(input_nnz_a),
      "input_nnz_b": real_bench_int_json(input_nnz_b),
      "predicted_multiply_adds": real_bench_int64_json(predicted_cost),
      "predicted_bitmap_word_scans": real_bench_int64_json(bitmap_scan_work),
      "operation": @json.Json::string(
        if square {
          "A * A"
        } else {
          "A * A^T (A*A is dimension-invalid for rectangular input)"
        },
      ),
      "transpose_conversion_time_ms": real_bench_double_json(transpose_ms),
      "transpose_conversion_memory": a0_mem_json(transpose_mem),
    })
  }
  let prealloc = a0_spgemm_preallocation_probe(b.cols, metrics)
  let symbolic = a0_spgemm_symbolic_probe(csr, b, metrics)
  let sink = [0.0]
  let total_f = fn() {
    let result = match @ops.matmul(csr, b) {
      Ok(value) => value
      Err(_) =>
        @core.SparseMatrix::{
          values: [],
          col_indices: [],
          row_ptr: [0],
          cols: 0,
        }
    }
    if result.values.length() > 0 {
      sink[0] = sink[0] + result.values[0]
    }
  }
  let (total_timing, total_mem) = a0_bench(metrics, total_f, 20000.0, 3)
  let matmul_result = @ops.matmul(csr, b)
  match matmul_result {
    Err(error) =>
      @json.Json::object({
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "rows": real_bench_int_json(rows),
        "cols": real_bench_int_json(cols),
        "input_nnz_a": real_bench_int_json(input_nnz_a),
        "input_nnz_b": real_bench_int_json(input_nnz_b),
        "predicted_multiply_adds": real_bench_int64_json(predicted_cost),
        "operation": @json.Json::string(
          if square {
            "A * A"
          } else {
            "A * A^T"
          },
        ),
        "preallocation": prealloc,
        "symbolic_probe": symbolic,
        "total": a0_case_json(total_timing, total_mem),
      })
    Ok(result) => {
      let output_nnz = result.values.length()
      let max_input_nnz = if input_nnz_a > input_nnz_b {
        input_nnz_a
      } else {
        input_nnz_b
      }
      let growth = if max_input_nnz > 0 {
        output_nnz.to_double() / max_input_nnz.to_double()
      } else {
        0.0
      }
      let fill_ratio = if rows > 0 && b.cols > 0 {
        let mut finite = true
        for value in result.values {
          if !a0_is_finite(value) {
            finite = false
          }
        }
        let _ = finite
        output_nnz.to_double() / (rows.to_double() * b.cols.to_double())
      } else {
        0.0
      }
      let numeric_excess_ms = total_timing.median_ms
      let output_conversion : Array[@json.Json] = []
      if output_nnz <= 3000000 {
        let (_, sell_conv_ms, sell_conv_mem) = a0_measure_call(metrics, () => {
          @core.csr_to_sell(result, 2)
        })
        output_conversion.push(
          @json.Json::object({
            "format": @json.Json::string("sell_sigma2"),
            "time_ms": real_bench_double_json(sell_conv_ms),
            "memory": a0_mem_json(sell_conv_mem),
          }),
        )
        let (_, bsr_conv_ms, bsr_conv_mem) = a0_measure_call(metrics, () => {
          @core.csr_to_bsr(result, 2)
        })
        output_conversion.push(
          @json.Json::object({
            "format": @json.Json::string("bsr_block2"),
            "time_ms": real_bench_double_json(bsr_conv_ms),
            "memory": a0_mem_json(bsr_conv_mem),
          }),
        )
      }
      @json.Json::object({
        "status": @json.Json::string("ok"),
        "rows": real_bench_int_json(rows),
        "cols": real_bench_int_json(cols),
        "output_rows": real_bench_int_json(rows),
        "output_cols": real_bench_int_json(b.cols),
        "input_nnz_a": real_bench_int_json(input_nnz_a),
        "input_nnz_b": real_bench_int_json(input_nnz_b),
        "output_nnz": real_bench_int_json(output_nnz),
        "nnz_growth_vs_max_input": real_bench_double_json(growth),
        "fill_ratio_output_over_rows_times_cols": real_bench_double_json(
          fill_ratio,
        ),
        "predicted_multiply_adds": real_bench_int64_json(predicted_cost),
        "operation": @json.Json::string(
          if square {
            "A * A"
          } else {
            "A * A^T"
          },
        ),
        "transpose_conversion_time_ms": real_bench_double_json(transpose_ms),
        "transpose_conversion_memory": a0_mem_json(transpose_mem),
        "preallocation": prealloc,
        "symbolic_probe": symbolic,
        "total": a0_case_json(total_timing, total_mem),
        "numeric_excess_over_symbolic_ms_note": @json.Json::string(
          "Production matmul fuses touched-bitmap pattern marking, numeric accumulation and output compaction; symbolic_probe and preallocation are separately measured microphases, total is the real library matmul timing.",
        ),
        "numeric_excess_ms": real_bench_double_json(numeric_excess_ms),
        "output_format_conversion": @json.Json::array(output_conversion),
        "fingerprint": real_bench_fingerprint_json(
          real_bench_fingerprint(result.values),
        ),
      })
    }
  }
}
