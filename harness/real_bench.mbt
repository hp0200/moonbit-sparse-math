///|
const REAL_BENCH_VECTOR_FORMULA : String = "x[i] = (i % 5) - 2"

///|
const REAL_BENCH_SPMV_TARGET_OPS : Int32 = 50_000_000

///|
const REAL_BENCH_PCG_TOL : Double = 1.0e-8

///|
const REAL_BENCH_PCG_MAX_ITER : Int32 = 3000

///|
const REAL_BENCH_GMRES_TOL : Double = 1.0e-8

///|
const REAL_BENCH_GMRES_MAX_ITER : Int32 = 300

///|
const REAL_BENCH_GMRES_RESTART_CAP : Int32 = 30

///|
const REAL_BENCH_SAMPLE_COUNT : Int32 = 16

///|
#cfg(target="native")
const REAL_BENCH_TARGET : String = "native"

///|
#cfg(target="wasm")
const REAL_BENCH_TARGET : String = "wasm"

///|
#cfg(target="wasm-gc")
const REAL_BENCH_TARGET : String = "wasm-gc"

///|
#cfg(target="js")
const REAL_BENCH_TARGET : String = "js"

///|
pub(all) struct RealBenchMatrixSpec {
  id : String
  category : String
  local_file : String
  rows : Int32
  cols : Int32
  expanded_nnz : Int32
  symmetric : Bool
  positive_definite : Bool
}

///|
priv struct RealBenchFingerprint {
  finite : Bool
  sum : Double
  norm2 : Double
  indices : Array[Int32]
  samples : Array[Double]
}

///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
pub fn real_bench_file_exists(path : String) -> Bool {
  let result = [false]
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try @fs.exists(path) catch {
      err => errors.push(err.to_string())
    } noraise {
      exists => result[0] = exists
    }
  }) catch {
    _ => return false
  }
  errors.length() == 0 && result[0]
}

///|
#cfg(not(any(target="native", target="wasm")))
pub fn real_bench_file_exists(_path : String) -> Bool {
  false
}

///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
fn real_bench_read_text(path : String) -> Result[String, String] {
  let text : Array[String] = [""]
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try @fs.read_text(path) catch {
      err => errors.push(err.to_string())
    } noraise {
      content => text[0] = content
    }
  }) catch {
    err => return Err("failed to initialize file I/O: \{err}")
  }
  if errors.length() > 0 {
    Err(errors[0])
  } else {
    Ok(text[0])
  }
}

///|
#cfg(not(any(target="native", target="wasm")))
fn real_bench_read_text(_path : String) -> Result[String, String] {
  Err("file I/O is unavailable on this target")
}

///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
fn real_bench_write_text(
  path : String,
  content : String,
) -> Result[Unit, String] {
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try @fs.write_text(path, content) catch {
      err => errors.push(err.to_string())
    } noraise {
      _ => ()
    }
  }) catch {
    err => return Err("failed to initialize file I/O: \{err}")
  }
  if errors.length() > 0 {
    Err(errors[0])
  } else {
    Ok(())
  }
}

///|
#cfg(not(any(target="native", target="wasm")))
fn real_bench_write_text(
  _path : String,
  _content : String,
) -> Result[Unit, String] {
  Err("file I/O is unavailable on this target")
}

///|
fn real_bench_double_json(value : Double) -> @json.Json {
  if value.is_nan() || value.is_inf() {
    @json.Json::null()
  } else {
    @json.Json::number(value)
  }
}

///|
fn real_bench_int_json(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn real_bench_int64_json(value : Int64) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn real_bench_sparse_error_label(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "DimensionMismatch"
    @core.SparseError::NumericalBreakdown => "NumericalBreakdown"
    @core.SparseError::NotConverged => "NotConverged"
    @core.SparseError::StructuralSingular => "StructuralSingular"
  }
}

///|
fn real_bench_vector(length : Int32) -> Array[Double] {
  let vector = Array::make(length, 0.0)
  for i = 0; i < length; i = i + 1 {
    vector[i] = (i % 5 - 2).to_double()
  }
  vector
}

///|
fn real_bench_fingerprint(values : Array[Double]) -> RealBenchFingerprint {
  let mut finite = true
  let mut sum = 0.0
  let mut squared = 0.0
  for value in values {
    if value.is_nan() || value.is_inf() {
      finite = false
    }
    sum = sum + value
    squared = squared + value * value
  }
  let norm2 = if finite { squared.sqrt() } else { 0.0 }
  let count = if values.length() < REAL_BENCH_SAMPLE_COUNT {
    values.length()
  } else {
    REAL_BENCH_SAMPLE_COUNT
  }
  let indices : Array[Int32] = []
  let samples : Array[Double] = []
  for i = 0; i < count; i = i + 1 {
    let index = if count <= 1 {
      0
    } else {
      i * (values.length() - 1) / (count - 1)
    }
    indices.push(index)
    samples.push(values[index])
  }
  RealBenchFingerprint::{ finite, sum, norm2, indices, samples, }
}

///|
fn real_bench_fingerprint_json(
  fingerprint : RealBenchFingerprint,
) -> @json.Json {
  let samples : Array[@json.Json] = []
  for i = 0; i < fingerprint.indices.length(); i = i + 1 {
    samples.push(
      @json.Json::object({
        "index": real_bench_int_json(fingerprint.indices[i]),
        "value": real_bench_double_json(fingerprint.samples[i]),
      }),
    )
  }
  @json.Json::object({
    "finite": @json.Json::boolean(fingerprint.finite),
    "sum": if fingerprint.finite {
      real_bench_double_json(fingerprint.sum)
    } else {
      @json.Json::null()
    },
    "norm2": if fingerprint.finite {
      real_bench_double_json(fingerprint.norm2)
    } else {
      @json.Json::null()
    },
    "samples": @json.Json::array(samples),
  })
}

///|
fn real_bench_repeat_count(nnz : Int32) -> Int32 {
  let computed = if nnz > 0 { REAL_BENCH_SPMV_TARGET_OPS / nnz } else { 3 }
  if computed < 3 {
    3
  } else if computed > 100 {
    100
  } else {
    computed
  }
}

///|
fn real_bench_csr_storage_bytes(csr : @core.SparseMatrix[Double]) -> Int64 {
  let nnz = csr.values.length().to_int64()
  let rows = (csr.row_ptr.length() - 1).to_int64()
  nnz * 12L + (rows + 1L) * 4L
}

///|
fn real_bench_observed_columns(csr : @core.SparseMatrix[Double]) -> Int32 {
  let mut columns = 0
  for col in csr.col_indices {
    if col >= 0 && col + 1 > columns {
      columns = col + 1
    }
  }
  columns
}

///|
fn real_bench_bandwidth(csr : @core.SparseMatrix[Double]) -> Int32 {
  let rows = csr.row_ptr.length() - 1
  let mut bandwidth = 0
  for row = 0; row < rows; row = row + 1 {
    for k = csr.row_ptr[row]; k < csr.row_ptr[row + 1]; k = k + 1 {
      let col = csr.col_indices[k]
      let distance = if row > col { row - col } else { col - row }
      if distance > bandwidth {
        bandwidth = distance
      }
    }
  }
  bandwidth
}

///|
fn real_bench_bandwidth_after(
  csr : @core.SparseMatrix[Double],
  perm : Array[Int32],
) -> Result[Int32, String] {
  let nodes = csr.row_ptr.length() - 1
  if perm.length() != nodes {
    return Err("RCM returned an invalid permutation length")
  }
  let inverse = Array::make(nodes, -1)
  for new_index = 0; new_index < nodes; new_index = new_index + 1 {
    let old_index = perm[new_index]
    if old_index < 0 || old_index >= nodes || inverse[old_index] != -1 {
      return Err("RCM returned an invalid permutation")
    }
    inverse[old_index] = new_index
  }
  let mut bandwidth = 0
  for row = 0; row < nodes; row = row + 1 {
    let new_row = inverse[row]
    for k = csr.row_ptr[row]; k < csr.row_ptr[row + 1]; k = k + 1 {
      let new_col = inverse[csr.col_indices[k]]
      let distance = if new_row > new_col {
        new_row - new_col
      } else {
        new_col - new_row
      }
      if distance > bandwidth {
        bandwidth = distance
      }
    }
  }
  Ok(bandwidth)
}

///|
fn real_bench_relative_residual(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  b : Array[Double],
) -> Result[Double, String] {
  let ax = match @core.spmv(csr, x) {
    Ok(value) => value
    Err(error) =>
      return Err(
        "failed to verify PCG residual: \{real_bench_sparse_error_label(error)}",
      )
  }
  if ax.length() != b.length() {
    return Err("PCG residual dimension mismatch")
  }
  let mut residual_sq = 0.0
  let mut rhs_sq = 0.0
  for i = 0; i < b.length(); i = i + 1 {
    let difference = b[i] - ax[i]
    residual_sq = residual_sq + difference * difference
    rhs_sq = rhs_sq + b[i] * b[i]
  }
  if residual_sq.is_nan() ||
    residual_sq.is_inf() ||
    rhs_sq.is_nan() ||
    rhs_sq.is_inf() {
    return Err("PCG residual contains a non-finite value")
  }
  if rhs_sq <= 0.0 {
    Ok(0.0)
  } else {
    Ok((residual_sq / rhs_sq).sqrt())
  }
}

///|
fn real_bench_measure_spmv(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[(Array[Double], Double, Int32), String] {
  let warmup = match @core.spmv(csr, x) {
    Ok(value) => value
    Err(error) =>
      return Err("spmv failed: \{real_bench_sparse_error_label(error)}")
  }
  let repeats = real_bench_repeat_count(csr.values.length())
  let mut last = warmup
  let mut sink = 0.0
  let started = @env.now()
  for _i = 0; _i < repeats; _i = _i + 1 {
    let result = match @core.spmv(csr, x) {
      Ok(value) => value
      Err(error) =>
        return Err("spmv failed: \{real_bench_sparse_error_label(error)}")
    }
    if result.length() > 0 {
      sink = sink + result[0]
    }
    last = result
  }
  let elapsed_ms = (@env.now() - started).to_double()
  if sink.is_nan() || sink.is_inf() {
    return Err("spmv produced non-finite values")
  }
  Ok((last, elapsed_ms / repeats.to_double(), repeats))
}

///|
fn real_bench_spmv_json(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[(@json.Json, Array[Double]), String] {
  let (result, time_ms, repeats) = match real_bench_measure_spmv(csr, x) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let fingerprint = real_bench_fingerprint(result)
  if !fingerprint.finite {
    return Err("spmv produced non-finite values")
  }
  let memory_bytes = real_bench_csr_storage_bytes(csr) +
    (x.length() + result.length()).to_int64() * 8L
  Ok(
    (
      @json.Json::object({
        "status": @json.Json::string("ok"),
        "time_ms": real_bench_double_json(time_ms),
        "repeats": real_bench_int_json(repeats),
        "timer": @json.Json::string("@env.now (ms) batch average"),
        "memory_estimate_bytes": real_bench_int64_json(memory_bytes),
        "memory_method": @json.Json::string("analytical_working_set"),
        "fingerprint": real_bench_fingerprint_json(fingerprint),
      }),
      result,
    ),
  )
}

///|
fn real_bench_trajectory_json(
  iterations : Array[Int32],
  residuals : Array[Double],
) -> @json.Json {
  let total = iterations.length()
  let max_points = 256
  let indices : Array[Int32] = []
  if total <= max_points {
    for index = 0; index < total; index = index + 1 {
      indices.push(index)
    }
  } else {
    for sample = 0; sample < max_points; sample = sample + 1 {
      let index = sample * (total - 1) / (max_points - 1)
      if indices.length() == 0 || indices[indices.length() - 1] != index {
        indices.push(index)
      }
    }
  }
  let points : Array[@json.Json] = []
  for index in indices {
    points.push(
      @json.Json::object({
        "iteration": real_bench_int_json(iterations[index]),
        "relative_residual": real_bench_double_json(residuals[index]),
      }),
    )
  }
  let last_iteration = if total > 0 { iterations[total - 1] } else { 0 }
  @json.Json::object({
    "total_iterations": real_bench_int_json(last_iteration),
    "sampled": @json.Json::boolean(total > max_points),
    "points": @json.Json::array(points),
  })
}

///|
fn real_bench_pcg_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
) -> @json.Json {
  if spec.rows != spec.cols {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "PCG requires a square symmetric positive definite matrix; matrix is rectangular",
      ),
    })
  }
  if !spec.positive_definite {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "PCG requires a symmetric positive definite matrix; manifest marks this matrix as non-SPD",
      ),
    })
  }
  let b = real_bench_vector(spec.rows)
  let trace_iterations : Array[Int32] = []
  let trace_residuals : Array[Double] = []
  let started = @env.now()
  let solved = @solvers.pcg_solve_typed_with_callback(
    csr,
    b,
    REAL_BENCH_PCG_TOL,
    REAL_BENCH_PCG_MAX_ITER,
    info => {
      trace_iterations.push(info.iteration)
      trace_residuals.push(info.relative_residual)
    },
  )
  let elapsed_ms = (@env.now() - started).to_double()
  match solved {
    Err(error) =>
      @json.Json::object({
        "status": @json.Json::string("failed"),
        "time_ms": real_bench_double_json(elapsed_ms),
        "tol": real_bench_double_json(REAL_BENCH_PCG_TOL),
        "max_iter": real_bench_int_json(REAL_BENCH_PCG_MAX_ITER),
        "preconditioner": @json.Json::string("jacobi"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "trajectory": real_bench_trajectory_json(
          trace_iterations, trace_residuals,
        ),
      })
    Ok(solution) => {
      let residual = match real_bench_relative_residual(csr, solution, b) {
        Ok(value) => value
        Err(message) =>
          return @json.Json::object({
            "status": @json.Json::string("failed"),
            "time_ms": real_bench_double_json(elapsed_ms),
            "tol": real_bench_double_json(REAL_BENCH_PCG_TOL),
            "max_iter": real_bench_int_json(REAL_BENCH_PCG_MAX_ITER),
            "preconditioner": @json.Json::string("jacobi"),
            "error": @json.Json::string(message),
          })
      }
      let fingerprint = real_bench_fingerprint(solution)
      let converged = fingerprint.finite &&
        !residual.is_nan() &&
        !residual.is_inf() &&
        residual <= 1.0e-6
      let memory_bytes = real_bench_csr_storage_bytes(csr) +
        b.length().to_int64() * 6L * 8L
      let iteration_count = if trace_iterations.length() > 0 {
        trace_iterations[trace_iterations.length() - 1]
      } else {
        0
      }
      @json.Json::object({
        "status": if converged {
          @json.Json::string("ok")
        } else {
          @json.Json::string("failed")
        },
        "time_ms": real_bench_double_json(elapsed_ms),
        "tol": real_bench_double_json(REAL_BENCH_PCG_TOL),
        "max_iter": real_bench_int_json(REAL_BENCH_PCG_MAX_ITER),
        "preconditioner": @json.Json::string("jacobi"),
        "iterations": real_bench_int_json(iteration_count),
        "final_relative_residual": real_bench_double_json(residual),
        "trajectory": real_bench_trajectory_json(
          trace_iterations, trace_residuals,
        ),
        "solution_fingerprint": real_bench_fingerprint_json(fingerprint),
        "memory_estimate_bytes": real_bench_int64_json(memory_bytes),
        "memory_method": @json.Json::string("analytical_working_set"),
      })
    }
  }
}

///|
fn real_bench_gmres_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
) -> @json.Json {
  if spec.rows != spec.cols {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "GMRES requires a square matrix; matrix is rectangular",
      ),
    })
  }
  if spec.positive_definite {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "GMRES baseline is scoped to non-SPD square matrices; SPD matrices use PCG",
      ),
    })
  }
  let b = real_bench_vector(spec.rows)
  let restart = if spec.rows < REAL_BENCH_GMRES_RESTART_CAP {
    spec.rows
  } else {
    REAL_BENCH_GMRES_RESTART_CAP
  }
  let restart = if restart <= 0 { 1 } else { restart }
  let trace_iterations : Array[Int32] = []
  let trace_residuals : Array[Double] = []
  let started = @env.now()
  let solved = @solvers.gmres_solve_with_callback(
    csr,
    b,
    restart,
    REAL_BENCH_GMRES_TOL,
    REAL_BENCH_GMRES_MAX_ITER,
    info => {
      trace_iterations.push(info.iteration)
      trace_residuals.push(info.relative_residual)
    },
  )
  let elapsed_ms = (@env.now() - started).to_double()
  let iteration_count = if trace_iterations.length() > 0 {
    trace_iterations[trace_iterations.length() - 1]
  } else {
    0
  }
  let restart_cycles = if restart > 0 {
    (iteration_count + restart - 1) / restart
  } else {
    0
  }
  let final_estimate = if trace_residuals.length() > 0 {
    trace_residuals[trace_residuals.length() - 1]
  } else {
    1.0
  }
  match solved {
    Err(error) => {
      let status = match error {
        @core.SparseError::NotConverged => "not_converged"
        _ => "failed"
      }
      @json.Json::object({
        "status": @json.Json::string(status),
        "time_ms": real_bench_double_json(elapsed_ms),
        "tol": real_bench_double_json(REAL_BENCH_GMRES_TOL),
        "rtol": real_bench_double_json(REAL_BENCH_GMRES_TOL),
        "atol": real_bench_double_json(0.0),
        "restart": real_bench_int_json(restart),
        "max_iter": real_bench_int_json(REAL_BENCH_GMRES_MAX_ITER),
        "max_iter_unit": @json.Json::string("total_inner_iterations"),
        "callback_type": @json.Json::string(
          "per_iteration_givens_relative_residual",
        ),
        "iterations": real_bench_int_json(iteration_count),
        "restart_cycles": real_bench_int_json(restart_cycles),
        "final_relative_residual": real_bench_double_json(final_estimate),
        "residual_source": @json.Json::string("trajectory_estimate"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "trajectory": real_bench_trajectory_json(
          trace_iterations, trace_residuals,
        ),
      })
    }
    Ok(solution) => {
      let residual = match real_bench_relative_residual(csr, solution, b) {
        Ok(value) => value
        Err(message) =>
          return @json.Json::object({
            "status": @json.Json::string("failed"),
            "time_ms": real_bench_double_json(elapsed_ms),
            "tol": real_bench_double_json(REAL_BENCH_GMRES_TOL),
            "rtol": real_bench_double_json(REAL_BENCH_GMRES_TOL),
            "atol": real_bench_double_json(0.0),
            "restart": real_bench_int_json(restart),
            "max_iter": real_bench_int_json(REAL_BENCH_GMRES_MAX_ITER),
            "max_iter_unit": @json.Json::string("total_inner_iterations"),
            "callback_type": @json.Json::string(
              "per_iteration_givens_relative_residual",
            ),
            "iterations": real_bench_int_json(iteration_count),
            "restart_cycles": real_bench_int_json(restart_cycles),
            "error": @json.Json::string(message),
            "trajectory": real_bench_trajectory_json(
              trace_iterations, trace_residuals,
            ),
          })
      }
      let fingerprint = real_bench_fingerprint(solution)
      let converged = fingerprint.finite &&
        !residual.is_nan() &&
        !residual.is_inf() &&
        residual <= 1.0e-6
      let memory_bytes = real_bench_csr_storage_bytes(csr) +
        b.length().to_int64() * (restart.to_int64() + 4L) * 8L
      @json.Json::object({
        "status": if converged {
          @json.Json::string("ok")
        } else {
          @json.Json::string("failed")
        },
        "time_ms": real_bench_double_json(elapsed_ms),
        "tol": real_bench_double_json(REAL_BENCH_GMRES_TOL),
        "rtol": real_bench_double_json(REAL_BENCH_GMRES_TOL),
        "atol": real_bench_double_json(0.0),
        "restart": real_bench_int_json(restart),
        "max_iter": real_bench_int_json(REAL_BENCH_GMRES_MAX_ITER),
        "max_iter_unit": @json.Json::string("total_inner_iterations"),
        "callback_type": @json.Json::string(
          "per_iteration_givens_relative_residual",
        ),
        "iterations": real_bench_int_json(iteration_count),
        "restart_cycles": real_bench_int_json(restart_cycles),
        "final_relative_residual": real_bench_double_json(residual),
        "residual_source": @json.Json::string("true_residual"),
        "trajectory": real_bench_trajectory_json(
          trace_iterations, trace_residuals,
        ),
        "solution_fingerprint": real_bench_fingerprint_json(fingerprint),
        "memory_estimate_bytes": real_bench_int64_json(memory_bytes),
        "memory_method": @json.Json::string("analytical_working_set"),
      })
    }
  }
}

///|
fn real_bench_rcm_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
) -> @json.Json {
  if spec.rows != spec.cols {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "RCM ordering is defined for square matrices; matrix is rectangular",
      ),
    })
  }
  let bandwidth_before = real_bench_bandwidth(csr)
  let started = @env.now()
  let perm = @core.rcm_ordering(csr)
  let elapsed_ms = (@env.now() - started).to_double()
  let bandwidth_after = match real_bench_bandwidth_after(csr, perm) {
    Ok(value) => value
    Err(message) =>
      return @json.Json::object({
        "status": @json.Json::string("failed"),
        "time_ms": real_bench_double_json(elapsed_ms),
        "error": @json.Json::string(message),
      })
  }
  let memory_bytes = real_bench_csr_storage_bytes(csr) +
    csr.values.length().to_int64() * 8L +
    spec.rows.to_int64() * 4L * 3L
  @json.Json::object({
    "status": @json.Json::string("ok"),
    "time_ms": real_bench_double_json(elapsed_ms),
    "timer": @json.Json::string("@env.now (ms) single run"),
    "memory_estimate_bytes": real_bench_int64_json(memory_bytes),
    "memory_method": @json.Json::string("analytical_working_set"),
    "symmetric_mode": @json.Json::boolean(false),
    "bandwidth_before": real_bench_int_json(bandwidth_before),
    "bandwidth_after": real_bench_int_json(bandwidth_after),
  })
}

///|
fn real_bench_compare_vectors(
  expected : Array[Double],
  actual : Array[Double],
) -> (Bool, Double) {
  if expected.length() != actual.length() {
    return (false, 0.0)
  }
  let mut matches = true
  let mut max_abs_diff = 0.0
  for i = 0; i < expected.length(); i = i + 1 {
    if actual[i].is_nan() || actual[i].is_inf() {
      matches = false
      continue
    }
    let difference = (actual[i] - expected[i]).abs()
    if difference > max_abs_diff {
      max_abs_diff = difference
    }
    let expected_abs = expected[i].abs()
    let actual_abs = actual[i].abs()
    let scale = if expected_abs > actual_abs {
      expected_abs
    } else {
      actual_abs
    }
    let tolerance = 1.0e-9 * (if scale > 1.0 { scale } else { 1.0 })
    if difference > tolerance {
      matches = false
    }
  }
  (matches, max_abs_diff)
}

///|
fn real_bench_sell_json(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  csr_result : Array[Double],
  spec : RealBenchMatrixSpec,
) -> @json.Json {
  let conversion_started = @env.now()
  let sell = @core.csr_to_sell(csr, 2)
  let conversion_ms = (@env.now() - conversion_started).to_double()
  let warmup = @core.spmv_sell_simd(sell, x)
  if warmup.length() != spec.rows {
    return @json.Json::object({
      "status": @json.Json::string("failed"),
      "conversion_time_ms": real_bench_double_json(conversion_ms),
      "error": @json.Json::string(
        "spmv_sell_simd returned an unexpected length",
      ),
    })
  }
  let repeats = real_bench_repeat_count(csr.values.length())
  let mut last = warmup
  let mut sink = 0.0
  let started = @env.now()
  for _i = 0; _i < repeats; _i = _i + 1 {
    let result = @core.spmv_sell_simd(sell, x)
    if result.length() > 0 {
      sink = sink + result[0]
    }
    last = result
  }
  let elapsed_ms = (@env.now() - started).to_double()
  let time_ms = elapsed_ms / repeats.to_double()
  let (matches, max_abs_diff) = real_bench_compare_vectors(csr_result, last)
  let padded_nnz = sell.values.length()
  let padding_ratio = if csr.values.length() > 0 {
    padded_nnz.to_double() / csr.values.length().to_double() - 1.0
  } else {
    0.0
  }
  let sell_bytes = sell.values.length().to_int64() * 12L +
    sell.slice_lengths.length().to_int64() * 4L +
    sell.slice_offsets.length().to_int64() * 4L +
    sell.row_lengths.length().to_int64() * 4L +
    sell.row_permutation.length().to_int64() * 4L +
    sell.inverse_permutation.length().to_int64() * 4L +
    (x.length() + spec.rows).to_int64() * 8L
  let finite = !sink.is_nan() && !sink.is_inf()
  @json.Json::object({
    "status": if finite {
      @json.Json::string("ok")
    } else {
      @json.Json::string("failed")
    },
    "conversion_time_ms": real_bench_double_json(conversion_ms),
    "time_ms": real_bench_double_json(time_ms),
    "repeats": real_bench_int_json(repeats),
    "timer": @json.Json::string("@env.now (ms) batch average"),
    "padded_nnz": real_bench_int_json(padded_nnz),
    "padding_ratio": real_bench_double_json(padding_ratio),
    "matches_spmv": @json.Json::boolean(matches),
    "max_abs_diff": real_bench_double_json(max_abs_diff),
    "memory_estimate_bytes": real_bench_int64_json(sell_bytes),
    "memory_method": @json.Json::string("analytical_working_set"),
    "fingerprint": real_bench_fingerprint_json(real_bench_fingerprint(last)),
  })
}

///|
/// Loads one Matrix Market matrix and runs the full benchmark suite on it.
pub fn real_bench_matrix_json_from_path(
  spec : RealBenchMatrixSpec,
  path : String,
) -> Result[@json.Json, String] {
  let csr = match @core.read_mtx(path) {
    Ok(value) => value
    Err(message) => return Err("\{spec.id}: read_mtx failed: \{message}")
  }
  let rows = csr.row_ptr.length() - 1
  if rows != spec.rows {
    return Err(
      "\{spec.id}: row count \{rows} does not match manifest \{spec.rows}",
    )
  }
  let observed_columns = real_bench_observed_columns(csr)
  if observed_columns > spec.cols {
    return Err(
      "\{spec.id}: column span \{observed_columns} exceeds manifest \{spec.cols}",
    )
  }
  let input_columns = if spec.rows == spec.cols {
    spec.cols
  } else if observed_columns > 0 {
    observed_columns
  } else {
    spec.cols
  }
  let x = real_bench_vector(input_columns)
  let (spmv_json, spmv_result) = match real_bench_spmv_json(csr, x) {
    Ok(value) => value
    Err(message) => return Err("\{spec.id}: \{message}")
  }
  let pcg_json = real_bench_pcg_json(csr, spec)
  let gmres_json = real_bench_gmres_json(csr, spec)
  let rcm_json = real_bench_rcm_json(csr, spec)
  let sell_json = real_bench_sell_json(csr, x, spmv_result, spec)
  Ok(
    @json.Json::object({
      "id": @json.Json::string(spec.id),
      "category": @json.Json::string(spec.category),
      "rows": real_bench_int_json(spec.rows),
      "cols": real_bench_int_json(spec.cols),
      "expanded_nnz": real_bench_int_json(spec.expanded_nnz),
      "observed_nnz": real_bench_int_json(csr.values.length()),
      "symmetric": @json.Json::boolean(spec.symmetric),
      "positive_definite": @json.Json::boolean(spec.positive_definite),
      "spmv": spmv_json,
      "pcg": pcg_json,
      "gmres": gmres_json,
      "rcm": rcm_json,
      "sell_simd": sell_json,
    }),
  )
}

///|
/// Loads one matrix using the path from its manifest spec.
pub fn real_bench_matrix_json(
  spec : RealBenchMatrixSpec,
) -> Result[@json.Json, String] {
  real_bench_matrix_json_from_path(spec, spec.local_file)
}

///|
pub fn real_bench_parse_manifest(
  content : String,
) -> Result[Array[RealBenchMatrixSpec], String] {
  let parsed = @json.parse(content) catch {
    err => return Err("failed to parse manifest JSON: \{err}")
  }
  let items = match parsed {
    { "matrices": Array(items), .. } => items
    _ => return Err("manifest must contain a 'matrices' array")
  }
  let specs : Array[RealBenchMatrixSpec] = []
  for index, item in items {
    let id = match item {
      { "id": String(value), .. } => value
      _ => return Err("manifest matrices[\{index}] is missing string 'id'")
    }
    let category = match item {
      { "category": String(value), .. } => value
      _ =>
        return Err("manifest matrices[\{index}] is missing string 'category'")
    }
    let local_file = match item {
      { "local_file": String(value), .. } => value
      _ =>
        return Err("manifest matrices[\{index}] is missing string 'local_file'")
    }
    let rows = match item {
      { "rows": Number(value, ..), .. } => value.to_int()
      _ => return Err("manifest matrices[\{index}] is missing numeric 'rows'")
    }
    let cols = match item {
      { "cols": Number(value, ..), .. } => value.to_int()
      _ => return Err("manifest matrices[\{index}] is missing numeric 'cols'")
    }
    let expanded_nnz = match item {
      { "expanded_nnz": Number(value, ..), .. } => value.to_int()
      _ =>
        return Err(
          "manifest matrices[\{index}] is missing numeric 'expanded_nnz'",
        )
    }
    let symmetric = match item {
      { "symmetric": True, .. } => true
      { "symmetric": False, .. } => false
      _ =>
        return Err("manifest matrices[\{index}] is missing boolean 'symmetric'")
    }
    let positive_definite = match item {
      { "positive_definite": True, .. } => true
      { "positive_definite": False, .. } => false
      _ =>
        return Err(
          "manifest matrices[\{index}] is missing boolean 'positive_definite'",
        )
    }
    specs.push(RealBenchMatrixSpec::{
      id,
      category,
      local_file,
      rows,
      cols,
      expanded_nnz,
      symmetric,
      positive_definite,
    })
  }
  Ok(specs)
}

///|
pub fn real_bench_load_manifest(
  path : String,
) -> Result[Array[RealBenchMatrixSpec], String] {
  let content = match real_bench_read_text(path) {
    Ok(value) => value
    Err(message) => return Err("failed to read manifest \{path}: \{message}")
  }
  real_bench_parse_manifest(content)
}

///|
pub fn real_bench_generate(
  manifest_path : String,
  only : Array[String],
) -> Result[String, String] {
  let specs = match real_bench_load_manifest(manifest_path) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let matrices : Array[@json.Json] = []
  let missing : Array[String] = []
  for spec in specs {
    if only.length() > 0 && !only.contains(spec.id) {
      continue
    }
    if !real_bench_file_exists(spec.local_file) {
      missing.push(spec.local_file)
      continue
    }
    let matrix_json = match real_bench_matrix_json(spec) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    matrices.push(matrix_json)
  }
  if missing.length() > 0 {
    let missing_text = missing.join(", ")
    return Err(
      "missing real matrices: \{missing_text}; run python tools/fetch_real_matrices.py first",
    )
  }
  if matrices.length() == 0 {
    return Err("no matrices selected")
  }
  let payload = @json.Json::object({
    "schema_version": real_bench_int_json(1),
    "generated_at_epoch_ms": @json.Json::string(@env.now().to_string()),
    "engine": @json.Json::string("MoonBit"),
    "target": @json.Json::string(REAL_BENCH_TARGET),
    "vector_formula": @json.Json::string(REAL_BENCH_VECTOR_FORMULA),
    "spmv": @json.Json::object({
      "target_ops": real_bench_int_json(REAL_BENCH_SPMV_TARGET_OPS),
      "timer": @json.Json::string("@env.now (ms) batch average"),
    }),
    "pcg": @json.Json::object({
      "tol": real_bench_double_json(REAL_BENCH_PCG_TOL),
      "max_iter": real_bench_int_json(REAL_BENCH_PCG_MAX_ITER),
      "preconditioner": @json.Json::string("jacobi"),
      "stopping_rule": @json.Json::string(
        "||r|| <= tol * max(||b||, 1) (library pcg_solve threshold)",
      ),
      "trajectory_note": @json.Json::string(
        "pcg_solve_typed_with_callback records the per-iteration recursive relative residual trajectory starting at iteration 0 with 1.0; legacy pcg_solve remains available without callback",
      ),
    }),
    "gmres": @json.Json::object({
      "tol": real_bench_double_json(REAL_BENCH_GMRES_TOL),
      "rtol": real_bench_double_json(REAL_BENCH_GMRES_TOL),
      "atol": real_bench_double_json(0.0),
      "restart": @json.Json::string("min(rows, 30)"),
      "restart_cap": real_bench_int_json(REAL_BENCH_GMRES_RESTART_CAP),
      "max_iter": real_bench_int_json(REAL_BENCH_GMRES_MAX_ITER),
      "max_iter_unit": @json.Json::string("total_inner_iterations"),
      "callback_type": @json.Json::string(
        "per_iteration_givens_relative_residual",
      ),
      "iteration_counting": @json.Json::string(
        "callback iteration 0 reports relative residual 1.0; each subsequent 1-based iteration is one Arnoldi step and continues across restart cycles",
      ),
      "stopping_rule": @json.Json::string(
        "|g_{k+1}| / ||b||_2 <= tol using the Givens-updated residual estimate; final ok additionally requires true relative residual <= 1e-6",
      ),
      "scipy_alignment": @json.Json::string(
        "SciPy gmres uses rtol=1e-8, atol=0.0, restart=min(rows,30), maxiter=ceil(300/restart) restart cycles and callback_type='pr_norm'; both baselines report total inner Arnoldi iterations and a trajectory starting at iteration 0 with relative residual 1.0",
      ),
    }),
    "memory": @json.Json::object({
      "method": @json.Json::string("analytical_working_set"),
      "note": @json.Json::string(
        "MoonBit baseline reports CSR storage plus active vector working set; it is an analytical estimate, not a process peak measurement.",
      ),
    }),
    "matrices": @json.Json::array(matrices),
  })
  Ok(payload.stringify(indent=2))
}

///|
fn real_bench_options(
  args : Array[String],
) -> Result[(String, String?, Array[String]), String] {
  let mut manifest = "test_data/manifest_real.json"
  let mut output : String? = None
  let mut only : Array[String] = []
  for arg in args {
    if arg.has_prefix("--manifest=") {
      manifest = match arg.strip_prefix("--manifest=") {
        Some(value) => value.to_owned()
        None => return Err("invalid --manifest argument")
      }
    } else if arg.has_prefix("--output=") {
      output = Some(
        match arg.strip_prefix("--output=") {
          Some(value) => value.to_owned()
          None => return Err("invalid --output argument")
        },
      )
    } else if arg.has_prefix("--only=") {
      let value = match arg.strip_prefix("--only=") {
        Some(text) => text
        None => return Err("invalid --only argument")
      }
      only = []
      for token in value.split(",") {
        let item = token.trim().to_owned()
        if item.length() > 0 {
          only.push(item)
        }
      }
    } else if arg.has_prefix("--") {
      return Err("unknown argument: \{arg}")
    }
  }
  Ok((manifest, output, only))
}

///|
/// CLI entry point used by the `harness/real_bench_runner` executable package.
pub fn real_bench_main(args : Array[String]) -> Unit {
  let (manifest, output, only) = match real_bench_options(args) {
    Ok(options) => options
    Err(message) => {
      println("error: \{message}")
      @env.exit(2)
    }
  }
  let json = match real_bench_generate(manifest, only) {
    Ok(value) => value
    Err(message) => {
      println("error: \{message}")
      @env.exit(2)
    }
  }
  match output {
    Some(path) =>
      match real_bench_write_text(path, json) {
        Ok(_) => println("wrote \{path}")
        Err(message) => {
          println("error: failed to write \{path}: \{message}")
          @env.exit(2)
        }
      }
    None => println(json)
  }
}
