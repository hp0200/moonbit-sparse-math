///|
/// Output format for result and report exporters.
#derive(Eq, Debug)
pub(all) enum ExportFormat {
  Text
  Csv
  Json
}

///|
fn export_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn export_is_nonnegative_finite(value : Double) -> Bool {
  export_is_finite(value) && value >= 0.0
}

///|
fn export_bool_text(value : Bool) -> String {
  if value {
    "true"
  } else {
    "false"
  }
}

///|
fn export_join_doubles(values : Array[Double]) -> String {
  let builder = StringBuilder()
  for index = 0; index < values.length(); index = index + 1 {
    if index > 0 {
      builder.write_string(";")
    }
    builder.write_string(values[index].to_string())
  }
  builder.to_string()
}

///|
fn export_join_ints(values : Array[Int32]) -> String {
  let builder = StringBuilder()
  for index = 0; index < values.length(); index = index + 1 {
    if index > 0 {
      builder.write_string(";")
    }
    builder.write_string(values[index].to_string())
  }
  builder.to_string()
}

///|
fn export_csv_escape(text : String) -> String {
  if text.contains(",") ||
    text.contains("\"") ||
    text.contains("\n") ||
    text.contains("\r") {
    "\"" + text.replace_all(old="\"", new="\"\"") + "\""
  } else {
    text
  }
}

///|
fn export_sparse_error_label(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "DimensionMismatch"
    @core.SparseError::NumericalBreakdown => "NumericalBreakdown"
    @core.SparseError::NotConverged => "NotConverged"
    @core.SparseError::StructuralSingular => "StructuralSingular"
  }
}

///|
fn export_positive_definite_label(
  status : @algebra.PositiveDefiniteStatus,
) -> String {
  match status {
    @algebra.PositiveDefiniteStatus::PositiveDefinite => "PositiveDefinite"
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite =>
      "NotPositiveDefinite"
    @algebra.PositiveDefiniteStatus::Undecidable => "Undecidable"
  }
}

///|
fn export_json_double_array(values : Array[Double]) -> @json.Json {
  let items : Array[@json.Json] = []
  for value in values {
    items.push(@json.Json::number(value))
  }
  @json.Json::array(items)
}

///|
fn export_json_int_array(values : Array[Int32]) -> @json.Json {
  let items : Array[@json.Json] = []
  for value in values {
    items.push(@json.Json::number(value.to_double()))
  }
  @json.Json::array(items)
}

///|
fn export_json_string_array(values : Array[String]) -> @json.Json {
  let items : Array[@json.Json] = []
  for value in values {
    items.push(@json.Json::string(value))
  }
  @json.Json::array(items)
}

///|
fn export_json_optional_double(value : Double?) -> @json.Json {
  match value {
    Some(number) => @json.Json::number(number)
    None => @json.Json::null()
  }
}

///|
/// Exports a numeric vector (for example a solution vector) to text, CSV, or
/// JSON text.
///
/// Text emits one value per line; CSV emits `index,value` rows with a header;
/// JSON emits an array of numbers. Every value must be finite, otherwise
/// `Err(NumericalBreakdown)` is returned and no output is produced. Empty
/// vectors are valid (`""`, `"index,value\n"`, `"[]"`).
pub fn export_vector(
  values : Array[Double],
  format : ExportFormat,
) -> Result[String, @core.SparseError] {
  for value in values {
    if !export_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  match format {
    ExportFormat::Text => {
      let builder = StringBuilder()
      for value in values {
        builder.write_string(value.to_string())
        builder.write_string("\n")
      }
      Ok(builder.to_string())
    }
    ExportFormat::Csv => {
      let builder = StringBuilder()
      builder.write_string("index,value\n")
      for index = 0; index < values.length(); index = index + 1 {
        builder.write_string(index.to_string())
        builder.write_string(",")
        builder.write_string(values[index].to_string())
        builder.write_string("\n")
      }
      Ok(builder.to_string())
    }
    ExportFormat::Json => Ok(export_json_double_array(values).stringify())
  }
}

///|
/// Exports Lanczos eigenpair reports with fields `index`, `eigenvalue`,
/// `residual_norm`, `converged`, and `eigenvector`.
///
/// Non-finite eigenvalues, residuals, or eigenvector entries, or negative
/// residual norms, return `Err(NumericalBreakdown)`. CSV encodes the vector
/// with `;` separators; JSON keeps `eigenvector` as an array and all other
/// report fields with the same names as `LanczosEigenpair`.
pub fn export_lanczos_eigenpairs(
  pairs : Array[LanczosEigenpair],
  format : ExportFormat,
) -> Result[String, @core.SparseError] {
  for pair in pairs {
    if !export_is_nonnegative_finite(pair.residual_norm) ||
      !export_is_finite(pair.eigenvalue) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for value in pair.eigenvector {
      if !export_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  match format {
    ExportFormat::Text => {
      let builder = StringBuilder()
      builder.write_string("count=\{pairs.length()}\n")
      for index = 0; index < pairs.length(); index = index + 1 {
        let pair = pairs[index]
        builder.write_string("pair[\{index}].eigenvalue=\{pair.eigenvalue}\n")
        builder.write_string(
          "pair[\{index}].residual_norm=\{pair.residual_norm}\n",
        )
        builder.write_string(
          "pair[\{index}].converged=\{export_bool_text(pair.converged)}\n",
        )
        builder.write_string(
          "pair[\{index}].eigenvector=\{export_join_doubles(pair.eigenvector)}\n",
        )
      }
      Ok(builder.to_string())
    }
    ExportFormat::Csv => {
      let builder = StringBuilder()
      builder.write_string(
        "index,eigenvalue,residual_norm,converged,eigenvector\n",
      )
      for index = 0; index < pairs.length(); index = index + 1 {
        let pair = pairs[index]
        builder.write_string(index.to_string())
        builder.write_string(",")
        builder.write_string(pair.eigenvalue.to_string())
        builder.write_string(",")
        builder.write_string(pair.residual_norm.to_string())
        builder.write_string(",")
        builder.write_string(export_bool_text(pair.converged))
        builder.write_string(",")
        builder.write_string(export_join_doubles(pair.eigenvector))
        builder.write_string("\n")
      }
      Ok(builder.to_string())
    }
    ExportFormat::Json => {
      let items : Array[@json.Json] = []
      for index = 0; index < pairs.length(); index = index + 1 {
        let pair = pairs[index]
        items.push(
          @json.Json::object({
            "index": @json.Json::number(index.to_double()),
            "eigenvalue": @json.Json::number(pair.eigenvalue),
            "residual_norm": @json.Json::number(pair.residual_norm),
            "converged": @json.Json::boolean(pair.converged),
            "eigenvector": export_json_double_array(pair.eigenvector),
          }),
        )
      }
      Ok(@json.Json::array(items).stringify())
    }
  }
}

///|
/// Exports Arnoldi Ritz value reports with fields `index`, `value.real`,
/// `value.imag`, `residual_norm`, and `converged`.
///
/// Non-finite real/imaginary parts or residuals, or negative residual norms,
/// return `Err(NumericalBreakdown)`. JSON stores `value` as an object with
/// `real` and `imag` fields; CSV flattens them into `value.real` and
/// `value.imag` columns.
pub fn export_arnoldi_ritz_values(
  reports : Array[ArnoldiRitzValue],
  format : ExportFormat,
) -> Result[String, @core.SparseError] {
  for report in reports {
    if !export_is_nonnegative_finite(report.residual_norm) ||
      !export_is_finite(report.value.real) ||
      !export_is_finite(report.value.imag) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  match format {
    ExportFormat::Text => {
      let builder = StringBuilder()
      builder.write_string("count=\{reports.length()}\n")
      for index = 0; index < reports.length(); index = index + 1 {
        let report = reports[index]
        builder.write_string("ritz[\{index}].value.real=\{report.value.real}\n")
        builder.write_string("ritz[\{index}].value.imag=\{report.value.imag}\n")
        builder.write_string(
          "ritz[\{index}].residual_norm=\{report.residual_norm}\n",
        )
        builder.write_string(
          "ritz[\{index}].converged=\{export_bool_text(report.converged)}\n",
        )
      }
      Ok(builder.to_string())
    }
    ExportFormat::Csv => {
      let builder = StringBuilder()
      builder.write_string(
        "index,value.real,value.imag,residual_norm,converged\n",
      )
      for index = 0; index < reports.length(); index = index + 1 {
        let report = reports[index]
        builder.write_string(index.to_string())
        builder.write_string(",")
        builder.write_string(report.value.real.to_string())
        builder.write_string(",")
        builder.write_string(report.value.imag.to_string())
        builder.write_string(",")
        builder.write_string(report.residual_norm.to_string())
        builder.write_string(",")
        builder.write_string(export_bool_text(report.converged))
        builder.write_string("\n")
      }
      Ok(builder.to_string())
    }
    ExportFormat::Json => {
      let items : Array[@json.Json] = []
      for index = 0; index < reports.length(); index = index + 1 {
        let report = reports[index]
        items.push(
          @json.Json::object({
            "index": @json.Json::number(index.to_double()),
            "value": @json.Json::object({
              "real": @json.Json::number(report.value.real),
              "imag": @json.Json::number(report.value.imag),
            }),
            "residual_norm": @json.Json::number(report.residual_norm),
            "converged": @json.Json::boolean(report.converged),
          }),
        )
      }
      Ok(@json.Json::array(items).stringify())
    }
  }
}

///|
/// Exports a facade `SolverReport` with the fields `solution`, `method_used`,
/// `iterations`, `residual`, and `diagnostic_msg`.
///
/// Non-finite solution entries or residual, or negative iterations/residual,
/// return `Err(NumericalBreakdown)`.
pub fn export_solver_report(
  report : SolverReport,
  format : ExportFormat,
) -> Result[String, @core.SparseError] {
  for value in report.solution {
    if !export_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if report.iterations < 0 || !export_is_nonnegative_finite(report.residual) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  match format {
    ExportFormat::Text => {
      let builder = StringBuilder()
      builder.write_string("method_used=\{report.method_used}\n")
      builder.write_string("iterations=\{report.iterations}\n")
      builder.write_string("residual=\{report.residual}\n")
      builder.write_string("solution=\{export_join_doubles(report.solution)}\n")
      builder.write_string("diagnostic_msg=\{report.diagnostic_msg}\n")
      Ok(builder.to_string())
    }
    ExportFormat::Csv => {
      let builder = StringBuilder()
      builder.write_string(
        "solution,method_used,iterations,residual,diagnostic_msg\n",
      )
      builder.write_string(export_join_doubles(report.solution))
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.method_used))
      builder.write_string(",")
      builder.write_string(report.iterations.to_string())
      builder.write_string(",")
      builder.write_string(report.residual.to_string())
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.diagnostic_msg))
      builder.write_string("\n")
      Ok(builder.to_string())
    }
    ExportFormat::Json =>
      Ok(
        @json.Json::object({
          "solution": export_json_double_array(report.solution),
          "method_used": @json.Json::string(report.method_used),
          "iterations": @json.Json::number(report.iterations.to_double()),
          "residual": @json.Json::number(report.residual),
          "diagnostic_msg": @json.Json::string(report.diagnostic_msg),
        }).stringify(),
      )
  }
}

///|
/// Exports an `IterativeSolverReport` preserving all report field names.
///
/// Non-finite or negative residual/elapsed values, negative iteration or nnz
/// counts, non-finite solution/history entries, or empty/invalid counts return
/// `Err(NumericalBreakdown)`. `error` is rendered as its `SparseError` variant
/// name (or empty text/CSV and `null` JSON when absent).
pub fn export_iterative_solver_report(
  report : IterativeSolverReport,
  format : ExportFormat,
) -> Result[String, @core.SparseError] {
  for value in report.solution {
    if !export_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in report.residual_history {
    if !export_is_nonnegative_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in report.preconditioned_residual_history {
    if !export_is_nonnegative_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if report.iterations < 0 ||
    report.matrix_nnz < 0 ||
    !export_is_nonnegative_finite(report.initial_residual_norm) ||
    !export_is_nonnegative_finite(report.final_residual_norm) ||
    !export_is_nonnegative_finite(report.elapsed_ms) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let error_text = match report.error {
    Some(error) => export_sparse_error_label(error)
    None => ""
  }
  match format {
    ExportFormat::Text => {
      let builder = StringBuilder()
      builder.write_string("method_used=\{report.method_used}\n")
      builder.write_string("converged=\{export_bool_text(report.converged)}\n")
      builder.write_string("failure_reason=\{report.failure_reason}\n")
      builder.write_string("error=\{error_text}\n")
      builder.write_string("iterations=\{report.iterations}\n")
      builder.write_string("matrix_nnz=\{report.matrix_nnz}\n")
      builder.write_string(
        "preconditioner_name=\{report.preconditioner_name}\n",
      )
      builder.write_string(
        "initial_residual_norm=\{report.initial_residual_norm}\n",
      )
      builder.write_string(
        "final_residual_norm=\{report.final_residual_norm}\n",
      )
      builder.write_string(
        "residual_history=\{export_join_doubles(report.residual_history)}\n",
      )
      builder.write_string(
        "preconditioned_residual_history=\{export_join_doubles(report.preconditioned_residual_history)}\n",
      )
      builder.write_string("elapsed_ms=\{report.elapsed_ms}\n")
      builder.write_string("solution=\{export_join_doubles(report.solution)}\n")
      Ok(builder.to_string())
    }
    ExportFormat::Csv => {
      let builder = StringBuilder()
      builder.write_string(
        "solution,method_used,converged,failure_reason,error,iterations,matrix_nnz,preconditioner_name,initial_residual_norm,final_residual_norm,residual_history,preconditioned_residual_history,elapsed_ms\n",
      )
      builder.write_string(export_join_doubles(report.solution))
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.method_used))
      builder.write_string(",")
      builder.write_string(export_bool_text(report.converged))
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.failure_reason))
      builder.write_string(",")
      builder.write_string(export_csv_escape(error_text))
      builder.write_string(",")
      builder.write_string(report.iterations.to_string())
      builder.write_string(",")
      builder.write_string(report.matrix_nnz.to_string())
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.preconditioner_name))
      builder.write_string(",")
      builder.write_string(report.initial_residual_norm.to_string())
      builder.write_string(",")
      builder.write_string(report.final_residual_norm.to_string())
      builder.write_string(",")
      builder.write_string(export_join_doubles(report.residual_history))
      builder.write_string(",")
      builder.write_string(
        export_join_doubles(report.preconditioned_residual_history),
      )
      builder.write_string(",")
      builder.write_string(report.elapsed_ms.to_string())
      builder.write_string("\n")
      Ok(builder.to_string())
    }
    ExportFormat::Json => {
      let error_json = match report.error {
        Some(error) => @json.Json::string(export_sparse_error_label(error))
        None => @json.Json::null()
      }
      Ok(
        @json.Json::object({
          "solution": export_json_double_array(report.solution),
          "method_used": @json.Json::string(report.method_used),
          "converged": @json.Json::boolean(report.converged),
          "failure_reason": @json.Json::string(report.failure_reason),
          "error": error_json,
          "iterations": @json.Json::number(report.iterations.to_double()),
          "matrix_nnz": @json.Json::number(report.matrix_nnz.to_double()),
          "preconditioner_name": @json.Json::string(report.preconditioner_name),
          "initial_residual_norm": @json.Json::number(
            report.initial_residual_norm,
          ),
          "final_residual_norm": @json.Json::number(report.final_residual_norm),
          "residual_history": export_json_double_array(report.residual_history),
          "preconditioned_residual_history": export_json_double_array(
            report.preconditioned_residual_history,
          ),
          "elapsed_ms": @json.Json::number(report.elapsed_ms),
        }).stringify(),
      )
    }
  }
}

///|
/// Exports a `NumericalHealthReport` preserving all report fields.
///
/// Non-finite or negative optional condition numbers and negative counts
/// return `Err(NumericalBreakdown)`; a missing condition estimate is valid and
/// is rendered as `none` in text, an empty CSV cell, or JSON `null`.
pub fn export_health_report(
  report : NumericalHealthReport,
  format : ExportFormat,
) -> Result[String, @core.SparseError] {
  if report.rows < 0 || report.cols < 0 || report.structural_rank < 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  match report.condition_number_estimate {
    Some(value) =>
      if !export_is_nonnegative_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    None => ()
  }
  let condition_text = match report.condition_number_estimate {
    Some(value) => value.to_string()
    None => "none"
  }
  let status_text = export_positive_definite_label(
    report.positive_definite_status,
  )
  match format {
    ExportFormat::Text => {
      let builder = StringBuilder()
      builder.write_string("rows=\{report.rows}\n")
      builder.write_string("cols=\{report.cols}\n")
      builder.write_string("square=\{export_bool_text(report.square)}\n")
      builder.write_string("symmetric=\{export_bool_text(report.symmetric)}\n")
      builder.write_string("positive_definite_status=\{status_text}\n")
      builder.write_string(
        "positive_definite_label=\{report.positive_definite_label}\n",
      )
      builder.write_string(
        "diagonally_dominant=\{export_bool_text(report.diagonally_dominant)}\n",
      )
      builder.write_string("condition_number_estimate=\{condition_text}\n")
      builder.write_string("conditioning=\{report.conditioning}\n")
      builder.write_string("structural_rank=\{report.structural_rank}\n")
      builder.write_string(
        "structurally_singular=\{export_bool_text(report.structurally_singular)}\n",
      )
      builder.write_string("singularity_risk=\{report.singularity_risk}\n")
      builder.write_string("notes=\{report.notes.join(";")}\n")
      Ok(builder.to_string())
    }
    ExportFormat::Csv => {
      let builder = StringBuilder()
      builder.write_string(
        "rows,cols,square,symmetric,positive_definite_status,positive_definite_label,diagonally_dominant,condition_number_estimate,conditioning,structural_rank,structurally_singular,singularity_risk,notes\n",
      )
      builder.write_string(report.rows.to_string())
      builder.write_string(",")
      builder.write_string(report.cols.to_string())
      builder.write_string(",")
      builder.write_string(export_bool_text(report.square))
      builder.write_string(",")
      builder.write_string(export_bool_text(report.symmetric))
      builder.write_string(",")
      builder.write_string(export_csv_escape(status_text))
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.positive_definite_label))
      builder.write_string(",")
      builder.write_string(export_bool_text(report.diagonally_dominant))
      builder.write_string(",")
      builder.write_string(condition_text)
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.conditioning))
      builder.write_string(",")
      builder.write_string(report.structural_rank.to_string())
      builder.write_string(",")
      builder.write_string(export_bool_text(report.structurally_singular))
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.singularity_risk))
      builder.write_string(",")
      builder.write_string(export_csv_escape(report.notes.join(";")))
      builder.write_string("\n")
      Ok(builder.to_string())
    }
    ExportFormat::Json =>
      Ok(
        @json.Json::object({
          "rows": @json.Json::number(report.rows.to_double()),
          "cols": @json.Json::number(report.cols.to_double()),
          "square": @json.Json::boolean(report.square),
          "symmetric": @json.Json::boolean(report.symmetric),
          "positive_definite_status": @json.Json::string(status_text),
          "positive_definite_label": @json.Json::string(
            report.positive_definite_label,
          ),
          "diagonally_dominant": @json.Json::boolean(report.diagonally_dominant),
          "condition_number_estimate": export_json_optional_double(
            report.condition_number_estimate,
          ),
          "conditioning": @json.Json::string(report.conditioning),
          "structural_rank": @json.Json::number(
            report.structural_rank.to_double(),
          ),
          "structurally_singular": @json.Json::boolean(
            report.structurally_singular,
          ),
          "singularity_risk": @json.Json::string(report.singularity_risk),
          "notes": export_json_string_array(report.notes),
        }).stringify(),
      )
  }
}

///|
/// Exports `GraphStructureStats` with fields `nodes`, `edges`, `degrees`,
/// `in_degrees`, `degree_distribution`, `isolated_nodes`, `self_loops`,
/// `self_loop_count`, `component_count`, and `component_sizes`.
///
/// Negative counts return `Err(NumericalBreakdown)`.
pub fn export_graph_structure_stats(
  stats : @algebra.GraphStructureStats,
  format : ExportFormat,
) -> Result[String, @core.SparseError] {
  if stats.nodes < 0 ||
    stats.edges < 0 ||
    stats.self_loop_count < 0 ||
    stats.component_count < 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for value in stats.degrees {
    if value < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in stats.in_degrees {
    if value < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for entry in stats.degree_distribution {
    if entry.0 < 0 || entry.1 < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in stats.isolated_nodes {
    if value < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in stats.self_loops {
    if value < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in stats.component_sizes {
    if value < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let distribution_text = StringBuilder()
  for index = 0; index < stats.degree_distribution.length(); index = index + 1 {
    if index > 0 {
      distribution_text.write_string(";")
    }
    let entry = stats.degree_distribution[index]
    distribution_text.write_string(entry.0.to_string())
    distribution_text.write_string(":")
    distribution_text.write_string(entry.1.to_string())
  }
  let distribution = distribution_text.to_string()
  match format {
    ExportFormat::Text => {
      let builder = StringBuilder()
      builder.write_string("nodes=\{stats.nodes}\n")
      builder.write_string("edges=\{stats.edges}\n")
      builder.write_string("degrees=\{export_join_ints(stats.degrees)}\n")
      builder.write_string("in_degrees=\{export_join_ints(stats.in_degrees)}\n")
      builder.write_string("degree_distribution=\{distribution}\n")
      builder.write_string(
        "isolated_nodes=\{export_join_ints(stats.isolated_nodes)}\n",
      )
      builder.write_string("self_loops=\{export_join_ints(stats.self_loops)}\n")
      builder.write_string("self_loop_count=\{stats.self_loop_count}\n")
      builder.write_string("component_count=\{stats.component_count}\n")
      builder.write_string(
        "component_sizes=\{export_join_ints(stats.component_sizes)}\n",
      )
      Ok(builder.to_string())
    }
    ExportFormat::Csv => {
      let builder = StringBuilder()
      builder.write_string(
        "nodes,edges,degrees,in_degrees,degree_distribution,isolated_nodes,self_loops,self_loop_count,component_count,component_sizes\n",
      )
      builder.write_string(stats.nodes.to_string())
      builder.write_string(",")
      builder.write_string(stats.edges.to_string())
      builder.write_string(",")
      builder.write_string(export_join_ints(stats.degrees))
      builder.write_string(",")
      builder.write_string(export_join_ints(stats.in_degrees))
      builder.write_string(",")
      builder.write_string(export_csv_escape(distribution))
      builder.write_string(",")
      builder.write_string(export_join_ints(stats.isolated_nodes))
      builder.write_string(",")
      builder.write_string(export_join_ints(stats.self_loops))
      builder.write_string(",")
      builder.write_string(stats.self_loop_count.to_string())
      builder.write_string(",")
      builder.write_string(stats.component_count.to_string())
      builder.write_string(",")
      builder.write_string(export_join_ints(stats.component_sizes))
      builder.write_string("\n")
      Ok(builder.to_string())
    }
    ExportFormat::Json => {
      let distribution_items : Array[@json.Json] = []
      for entry in stats.degree_distribution {
        distribution_items.push(
          @json.Json::object({
            "degree": @json.Json::number(entry.0.to_double()),
            "count": @json.Json::number(entry.1.to_double()),
          }),
        )
      }
      Ok(
        @json.Json::object({
          "nodes": @json.Json::number(stats.nodes.to_double()),
          "edges": @json.Json::number(stats.edges.to_double()),
          "degrees": export_json_int_array(stats.degrees),
          "in_degrees": export_json_int_array(stats.in_degrees),
          "degree_distribution": @json.Json::array(distribution_items),
          "isolated_nodes": export_json_int_array(stats.isolated_nodes),
          "self_loops": export_json_int_array(stats.self_loops),
          "self_loop_count": @json.Json::number(
            stats.self_loop_count.to_double(),
          ),
          "component_count": @json.Json::number(
            stats.component_count.to_double(),
          ),
          "component_sizes": export_json_int_array(stats.component_sizes),
        }).stringify(),
      )
    }
  }
}

///|
/// Exports `FillInAnalysis` with fields `n`, `ordered`, `permutation`,
/// `original_nnz`, `original_lower_nnz`, `factor_nnz`, `fill_nnz`,
/// `fill_ratio`, and `factor_to_matrix_ratio`.
///
/// Negative counts/indices or non-finite/negative ratios return
/// `Err(NumericalBreakdown)`.
pub fn export_fill_analysis(
  analysis : FillInAnalysis,
  format : ExportFormat,
) -> Result[String, @core.SparseError] {
  if analysis.n < 0 ||
    analysis.original_nnz < 0 ||
    analysis.original_lower_nnz < 0 ||
    analysis.factor_nnz < 0 ||
    analysis.fill_nnz < 0 ||
    !export_is_nonnegative_finite(analysis.fill_ratio) ||
    !export_is_nonnegative_finite(analysis.factor_to_matrix_ratio) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for value in analysis.permutation {
    if value < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  match format {
    ExportFormat::Text => {
      let builder = StringBuilder()
      builder.write_string("n=\{analysis.n}\n")
      builder.write_string("ordered=\{export_bool_text(analysis.ordered)}\n")
      builder.write_string(
        "permutation=\{export_join_ints(analysis.permutation)}\n",
      )
      builder.write_string("original_nnz=\{analysis.original_nnz}\n")
      builder.write_string(
        "original_lower_nnz=\{analysis.original_lower_nnz}\n",
      )
      builder.write_string("factor_nnz=\{analysis.factor_nnz}\n")
      builder.write_string("fill_nnz=\{analysis.fill_nnz}\n")
      builder.write_string("fill_ratio=\{analysis.fill_ratio}\n")
      builder.write_string(
        "factor_to_matrix_ratio=\{analysis.factor_to_matrix_ratio}\n",
      )
      Ok(builder.to_string())
    }
    ExportFormat::Csv => {
      let builder = StringBuilder()
      builder.write_string(
        "n,ordered,permutation,original_nnz,original_lower_nnz,factor_nnz,fill_nnz,fill_ratio,factor_to_matrix_ratio\n",
      )
      builder.write_string(analysis.n.to_string())
      builder.write_string(",")
      builder.write_string(export_bool_text(analysis.ordered))
      builder.write_string(",")
      builder.write_string(
        export_csv_escape(export_join_ints(analysis.permutation)),
      )
      builder.write_string(",")
      builder.write_string(analysis.original_nnz.to_string())
      builder.write_string(",")
      builder.write_string(analysis.original_lower_nnz.to_string())
      builder.write_string(",")
      builder.write_string(analysis.factor_nnz.to_string())
      builder.write_string(",")
      builder.write_string(analysis.fill_nnz.to_string())
      builder.write_string(",")
      builder.write_string(analysis.fill_ratio.to_string())
      builder.write_string(",")
      builder.write_string(analysis.factor_to_matrix_ratio.to_string())
      builder.write_string("\n")
      Ok(builder.to_string())
    }
    ExportFormat::Json =>
      Ok(
        @json.Json::object({
          "n": @json.Json::number(analysis.n.to_double()),
          "ordered": @json.Json::boolean(analysis.ordered),
          "permutation": export_json_int_array(analysis.permutation),
          "original_nnz": @json.Json::number(analysis.original_nnz.to_double()),
          "original_lower_nnz": @json.Json::number(
            analysis.original_lower_nnz.to_double(),
          ),
          "factor_nnz": @json.Json::number(analysis.factor_nnz.to_double()),
          "fill_nnz": @json.Json::number(analysis.fill_nnz.to_double()),
          "fill_ratio": @json.Json::number(analysis.fill_ratio),
          "factor_to_matrix_ratio": @json.Json::number(
            analysis.factor_to_matrix_ratio,
          ),
        }).stringify(),
      )
  }
}

///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
fn export_write_text_file(
  path : String,
  content : String,
) -> Result[Unit, @core.SparseError] {
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try @fs.write_text(path, content) catch {
      err => errors.push(err.to_string())
    } noraise {
      _ => ()
    }
  }) catch {
    _ => return Err(@core.SparseError::NumericalBreakdown)
  }
  if errors.length() > 0 {
    Err(@core.SparseError::NumericalBreakdown)
  } else {
    Ok(())
  }
}

///|
#cfg(not(any(target="native", target="wasm")))
fn export_write_text_file(
  _path : String,
  _content : String,
) -> Result[Unit, @core.SparseError] {
  Err(@core.SparseError::NumericalBreakdown)
}

///|
/// Serializes a vector and writes it to `path`; invalid/non-finite vectors
/// return `Err` without touching the file.
pub fn write_vector_file(
  path : String,
  values : Array[Double],
  format : ExportFormat,
) -> Result[Unit, @core.SparseError] {
  let content = match export_vector(values, format) {
    Ok(text) => text
    Err(error) => return Err(error)
  }
  export_write_text_file(path, content)
}

///|
/// Serializes Lanczos eigenpairs and writes them to `path`; invalid reports
/// return `Err` without touching the file.
pub fn write_lanczos_eigenpairs_file(
  path : String,
  pairs : Array[LanczosEigenpair],
  format : ExportFormat,
) -> Result[Unit, @core.SparseError] {
  let content = match export_lanczos_eigenpairs(pairs, format) {
    Ok(text) => text
    Err(error) => return Err(error)
  }
  export_write_text_file(path, content)
}

///|
/// Serializes Arnoldi Ritz reports and writes them to `path`; invalid reports
/// return `Err` without touching the file.
pub fn write_arnoldi_ritz_values_file(
  path : String,
  reports : Array[ArnoldiRitzValue],
  format : ExportFormat,
) -> Result[Unit, @core.SparseError] {
  let content = match export_arnoldi_ritz_values(reports, format) {
    Ok(text) => text
    Err(error) => return Err(error)
  }
  export_write_text_file(path, content)
}

///|
/// Serializes a `SolverReport` and writes it to `path`; invalid/non-finite
/// reports return `Err` without touching the file.
pub fn write_solver_report_file(
  path : String,
  report : SolverReport,
  format : ExportFormat,
) -> Result[Unit, @core.SparseError] {
  let content = match export_solver_report(report, format) {
    Ok(text) => text
    Err(error) => return Err(error)
  }
  export_write_text_file(path, content)
}

///|
/// Serializes an `IterativeSolverReport` and writes it to `path`; invalid
/// reports return `Err` without touching the file.
pub fn write_iterative_solver_report_file(
  path : String,
  report : IterativeSolverReport,
  format : ExportFormat,
) -> Result[Unit, @core.SparseError] {
  let content = match export_iterative_solver_report(report, format) {
    Ok(text) => text
    Err(error) => return Err(error)
  }
  export_write_text_file(path, content)
}

///|
/// Serializes a `NumericalHealthReport` and writes it to `path`; invalid
/// reports return `Err` without touching the file.
pub fn write_health_report_file(
  path : String,
  report : NumericalHealthReport,
  format : ExportFormat,
) -> Result[Unit, @core.SparseError] {
  let content = match export_health_report(report, format) {
    Ok(text) => text
    Err(error) => return Err(error)
  }
  export_write_text_file(path, content)
}

///|
/// Serializes `GraphStructureStats` and writes them to `path`; invalid stats
/// return `Err` without touching the file.
pub fn write_graph_structure_stats_file(
  path : String,
  stats : @algebra.GraphStructureStats,
  format : ExportFormat,
) -> Result[Unit, @core.SparseError] {
  let content = match export_graph_structure_stats(stats, format) {
    Ok(text) => text
    Err(error) => return Err(error)
  }
  export_write_text_file(path, content)
}

///|
/// Serializes `FillInAnalysis` and writes it to `path`; invalid analyses
/// return `Err` without touching the file.
pub fn write_fill_analysis_file(
  path : String,
  analysis : FillInAnalysis,
  format : ExportFormat,
) -> Result[Unit, @core.SparseError] {
  let content = match export_fill_analysis(analysis, format) {
    Ok(text) => text
    Err(error) => return Err(error)
  }
  export_write_text_file(path, content)
}
