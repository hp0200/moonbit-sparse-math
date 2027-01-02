///|
/// A4 streaming parser + zero-copy pipeline engine. Matrix Market/CSV chunks
/// are parsed in two validation passes directly into Workspace int arrays and a
/// 64B-aligned AlignedBlock, then sorted/merged into a CSR view whose lifetime
/// is tied to the Workspace (single-threaded contract, like A1 views).

///|
pub(all) struct ZeroCopyStreamParseReport {
  format : String
  chunks_processed : Int32
  input_bytes : Int64
  rows : Int32
  cols : Int32
  nnz : Int32
  raw_nnz : Int32
  parser_materialization_count : Int32
  text_concatenation_copy_count : Int32
  zero_copy_view : Bool
  workspace_pool_allocations_delta : Int64
  workspace_pool_bytes_delta : Int64
  workspace_reuse_hits_delta : Int64
  aligned_allocations_delta : Int64
  aligned_bytes_allocated_delta : Int64
  aligned_peak_live_bytes : Int64
  peak_bytes : Int64
  bounds_validated : Bool
  finite_validated : Bool
  alignment_mode : AlignmentMode
  alignment_verified : Bool
  note : String
}

///|
pub(all) struct ZeroCopyStreamParseResult {
  view : ZeroCopyCsrView
  report : ZeroCopyStreamParseReport
}

///|
pub struct ZeroCopyPipelineEngine {
  workspace : Workspace
}

///|
pub fn ZeroCopyPipelineEngine::new() -> ZeroCopyPipelineEngine {
  ZeroCopyPipelineEngine::{ workspace: Workspace::new(), }
}

///|
pub fn ZeroCopyPipelineEngine::default() -> ZeroCopyPipelineEngine {
  ZeroCopyPipelineEngine::new()
}

///|
pub fn ZeroCopyPipelineEngine::with_workspace(
  workspace : Workspace,
) -> ZeroCopyPipelineEngine {
  ZeroCopyPipelineEngine::{ workspace, }
}

///|
pub fn ZeroCopyPipelineEngine::workspace(
  self : ZeroCopyPipelineEngine,
) -> Workspace {
  self.workspace
}

///|
fn zero_copy_stream_error(text : String) -> @core.SparseError {
  if text.contains("non-finite") {
    @core.SparseError::NumericalBreakdown
  } else {
    @core.SparseError::DimensionMismatch
  }
}

///|
fn zero_copy_chunks_bytes(chunks : Array[String]) -> Int64 {
  let mut total = 0L
  for chunk in chunks {
    total = total + chunk.length().to_int64()
  }
  total
}

///|
fn zero_copy_stream_report_build(
  format : String,
  chunks : Array[String],
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  raw_nnz : Int32,
  block_mode : AlignmentMode,
  block_aligned : Bool,
  before : WorkspaceStats,
  after : WorkspaceStats,
  aligned_before : WorkspaceAlignedStats,
  aligned_after : WorkspaceAlignedStats,
  note : String,
) -> ZeroCopyStreamParseReport {
  let (peak, _pool_peak, _aligned_peak) = {
    let pool_peak_delta = after.pool.peak_live_bytes - before.pool.live_bytes
    let aligned_peak_delta = aligned_after.peak_live_bytes -
      aligned_before.live_bytes
    let safe_pool = if pool_peak_delta > 0L { pool_peak_delta } else { 0L }
    let safe_aligned = if aligned_peak_delta > 0L {
      aligned_peak_delta
    } else {
      0L
    }
    (safe_pool + safe_aligned, safe_pool, safe_aligned)
  }
  ZeroCopyStreamParseReport::{
    format,
    chunks_processed: chunks.length(),
    input_bytes: zero_copy_chunks_bytes(chunks),
    rows,
    cols,
    nnz,
    raw_nnz,
    parser_materialization_count: 1,
    text_concatenation_copy_count: 0,
    zero_copy_view: true,
    workspace_pool_allocations_delta: after.pool.allocations -
    before.pool.allocations,
    workspace_pool_bytes_delta: after.pool.allocation_bytes -
    before.pool.allocation_bytes,
    workspace_reuse_hits_delta: after.reuse_hits - before.reuse_hits,
    aligned_allocations_delta: aligned_after.allocations -
    aligned_before.allocations,
    aligned_bytes_allocated_delta: aligned_after.bytes_allocated -
    aligned_before.bytes_allocated,
    aligned_peak_live_bytes: aligned_after.peak_live_bytes,
    peak_bytes: peak,
    bounds_validated: true,
    finite_validated: true,
    alignment_mode: block_mode,
    alignment_verified: block_aligned,
    note,
  }
}

///|
fn zero_copy_sort_merge_rows(
  row_ptr : Array[Int32],
  col_indices : Array[Int32],
  values : AlignedBlock,
  rows : Int32,
  raw_nnz : Int32,
) -> Result[Int32, @core.SparseError] {
  let mut out_cursor = 0
  for row = 0; row < rows; row = row + 1 {
    let start = row_ptr[row]
    let end = row_ptr[row + 1]
    if start < 0 || end < start || end > raw_nnz {
      return Err(@core.SparseError::DimensionMismatch)
    }
    // Insertion sort by ascending column within the row (values move in sync).
    for current = start + 1; current < end; current = current + 1 {
      let key_col = col_indices[current]
      let key_val = match values.get(current) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let mut cursor = current
      while cursor > start && col_indices[cursor - 1] > key_col {
        col_indices[cursor] = col_indices[cursor - 1]
        let previous = match values.get(cursor - 1) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        match values.set(cursor, previous) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
        cursor = cursor - 1
      }
      col_indices[cursor] = key_col
      match values.set(cursor, key_val) {
        Ok(_) => ()
        Err(error) => return Err(error)
      }
    }
    let merged_start = out_cursor
    let mut last_col = -1
    for position = start; position < end; position = position + 1 {
      let col = col_indices[position]
      let value = match values.get(position) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      if out_cursor > merged_start && col == last_col {
        let previous = match values.get(out_cursor - 1) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        let combined = previous + value
        if !runtime_is_finite(combined) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        match values.set(out_cursor - 1, combined) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
      } else {
        col_indices[out_cursor] = col
        match values.set(out_cursor, value) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
        last_col = col
        out_cursor = out_cursor + 1
      }
    }
    row_ptr[row] = merged_start
  }
  row_ptr[rows] = out_cursor
  Ok(out_cursor)
}

///|
/// Parses Matrix Market chunks into a Workspace-backed zero-copy CSR view.
/// A validation pass determines counts without storing entries, a count pass
/// builds row offsets, and a fill pass writes directly into Workspace storage;
/// duplicate coordinates are merged and columns sorted per row exactly like
/// `from_coo`.
pub fn zero_copy_parse_mtx_chunks(
  chunks : Array[String],
  workspace : Workspace,
) -> Result[ZeroCopyStreamParseResult, @core.SparseError] {
  workspace.reset_peak_memory()
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  let meta = match
    @core.mtx_visit_chunks(chunks, (row, col, value) => {
      let _ = (row, col, value)
      Ok(())
    }) {
    Ok(value) => value
    Err(error) => return Err(zero_copy_stream_error(error))
  }
  let rows = meta.rows
  let cols = meta.cols
  let raw_nnz = meta.raw_nnz
  if rows < 0 || cols < 0 || raw_nnz < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let row_ptr = match workspace.temp_ints("stream.csr.row_ptr", rows + 1) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for row = 0; row <= rows; row = row + 1 {
    row_ptr[row] = 0
  }
  match
    @core.mtx_visit_chunks(chunks, (row, col, value) => {
      let _ = (col, value)
      if row < 0 || row >= rows {
        return Err("row index outside matrix dimensions")
      }
      row_ptr[row] = row_ptr[row] + 1
      Ok(())
    }) {
    Ok(_) => ()
    Err(error) => return Err(zero_copy_stream_error(error))
  }
  let mut running = 0
  for row = 0; row < rows; row = row + 1 {
    let count = row_ptr[row]
    row_ptr[row] = running
    running = running + count
  }
  row_ptr[rows] = running
  if running != raw_nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let cursor = match workspace.temp_ints("stream.csr.cursor", rows) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for row = 0; row < rows; row = row + 1 {
    cursor[row] = row_ptr[row]
  }
  let col_indices = match
    workspace.temp_ints("stream.csr.col_indices", raw_nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let values = match
    workspace.temp_aligned_block("stream.csr.values", raw_nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match
    @core.mtx_visit_chunks(chunks, (row, col, value) => {
      if row < 0 || row >= rows || col < 0 || col >= cols {
        return Err("entry coordinates outside matrix dimensions")
      }
      let position = cursor[row]
      if position < 0 || position >= raw_nnz {
        return Err("row cursor exceeded nnz capacity")
      }
      cursor[row] = position + 1
      col_indices[position] = col
      match values.set(position, value) {
        Ok(_) => Ok(())
        Err(_) =>
          Err("failed to write staged value into aligned Workspace block")
      }
    }) {
    Ok(_) => ()
    Err(error) => return Err(zero_copy_stream_error(error))
  }
  let final_nnz = match
    zero_copy_sort_merge_rows(row_ptr, col_indices, values, rows, raw_nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let view = ZeroCopyCsrView::{
    backing: CsrWorkspaceStaged(WorkspaceStagedCsr::{
      row_ptr,
      col_indices,
      values,
      capacity_nnz: raw_nnz,
    }),
    rows,
    cols,
    nnz: final_nnz,
  }
  match zero_copy_csr_validate(view) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  Ok(ZeroCopyStreamParseResult::{
    view,
    report: zero_copy_stream_report_build(
      "matrix_market",
      chunks,
      rows,
      cols,
      final_nnz,
      raw_nnz,
      values.mode(),
      values.address_aligned(),
      before,
      after,
      aligned_before,
      aligned_after,
      "Matrix Market chunks streamed through two validation passes into Workspace staging; duplicates merged per row",
    ),
  })
}

///|
/// Parses dense CSV chunks into a Workspace-backed zero-copy CSR view.
pub fn zero_copy_parse_csv_chunks(
  chunks : Array[String],
  workspace : Workspace,
) -> Result[ZeroCopyStreamParseResult, @core.SparseError] {
  workspace.reset_peak_memory()
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  let counter = [0]
  let meta = match
    @core.csv_visit_chunks(chunks, (row, col, value) => {
      let _ = (row, col, value)
      counter[0] = counter[0] + 1
      Ok(())
    }) {
    Ok(value) => value
    Err(error) => return Err(zero_copy_stream_error(error))
  }
  let rows = meta.rows
  let cols = meta.cols
  let nnz = counter[0]
  if rows <= 0 || cols <= 0 || nnz < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let row_ptr = match workspace.temp_ints("stream.csr.row_ptr", rows + 1) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for row = 0; row <= rows; row = row + 1 {
    row_ptr[row] = 0
  }
  let col_indices = match workspace.temp_ints("stream.csr.col_indices", nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let values = match workspace.temp_aligned_block("stream.csr.values", nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let state = [0, 0] // [last_row, write_pos]
  match
    @core.csv_visit_chunks(chunks, (row, col, value) => {
      if row < state[0] || row >= rows || col < 0 || col >= cols {
        return Err("csv row/column outside dimensions")
      }
      while state[0] < row {
        row_ptr[state[0] + 1] = state[1]
        state[0] = state[0] + 1
      }
      let position = state[1]
      if position < 0 || position >= nnz {
        return Err("csv entry count exceeded scan nnz")
      }
      col_indices[position] = col
      match values.set(position, value) {
        Ok(_) => ()
        Err(_) => return Err("failed to write csv value into Workspace block")
      }
      state[1] = position + 1
      Ok(())
    }) {
    Ok(_) => ()
    Err(error) => return Err(zero_copy_stream_error(error))
  }
  while state[0] < rows {
    row_ptr[state[0] + 1] = state[1]
    state[0] = state[0] + 1
  }
  if state[1] != nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let view = ZeroCopyCsrView::{
    backing: CsrWorkspaceStaged(WorkspaceStagedCsr::{
      row_ptr,
      col_indices,
      values,
      capacity_nnz: nnz,
    }),
    rows,
    cols,
    nnz,
  }
  match zero_copy_csr_validate(view) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  Ok(ZeroCopyStreamParseResult::{
    view,
    report: zero_copy_stream_report_build(
      "csv",
      chunks,
      rows,
      cols,
      nnz,
      nnz,
      values.mode(),
      values.address_aligned(),
      before,
      after,
      aligned_before,
      aligned_after,
      "CSV chunks streamed through validation/count pass and direct Workspace fill",
    ),
  })
}

///|
/// Reads a Matrix Market file in line-bounded text chunks and parses it through
/// the Workspace streaming pipeline.
pub fn zero_copy_parse_mtx_file(
  path : String,
  workspace : Workspace,
  chunk_bytes~ : Int32 = 65536,
) -> Result[ZeroCopyStreamParseResult, @core.SparseError] {
  let chunks = match @core.read_text_file_chunks(path, chunk_bytes) {
    Ok(value) => value
    Err(_) => return Err(@core.SparseError::NumericalBreakdown)
  }
  zero_copy_parse_mtx_chunks(chunks, workspace)
}

///|
pub fn zero_copy_parse_csv_file(
  path : String,
  workspace : Workspace,
  chunk_bytes~ : Int32 = 65536,
) -> Result[ZeroCopyStreamParseResult, @core.SparseError] {
  let chunks = match @core.read_text_file_chunks(path, chunk_bytes) {
    Ok(value) => value
    Err(_) => return Err(@core.SparseError::NumericalBreakdown)
  }
  zero_copy_parse_csv_chunks(chunks, workspace)
}

///|
pub fn ZeroCopyPipelineEngine::import_mtx_chunks(
  self : ZeroCopyPipelineEngine,
  chunks : Array[String],
) -> Result[ZeroCopyStreamParseResult, @core.SparseError] {
  zero_copy_parse_mtx_chunks(chunks, self.workspace)
}

///|
pub fn ZeroCopyPipelineEngine::import_csv_chunks(
  self : ZeroCopyPipelineEngine,
  chunks : Array[String],
) -> Result[ZeroCopyStreamParseResult, @core.SparseError] {
  zero_copy_parse_csv_chunks(chunks, self.workspace)
}

///|
pub fn ZeroCopyPipelineEngine::import_mtx_file(
  self : ZeroCopyPipelineEngine,
  path : String,
  chunk_bytes~ : Int32 = 65536,
) -> Result[ZeroCopyStreamParseResult, @core.SparseError] {
  zero_copy_parse_mtx_file(path, self.workspace, chunk_bytes~)
}

///|
pub fn ZeroCopyPipelineEngine::import_csv_file(
  self : ZeroCopyPipelineEngine,
  path : String,
  chunk_bytes~ : Int32 = 65536,
) -> Result[ZeroCopyStreamParseResult, @core.SparseError] {
  zero_copy_parse_csv_file(path, self.workspace, chunk_bytes~)
}

///|
pub fn ZeroCopyPipelineEngine::import_csr_managed(
  self : ZeroCopyPipelineEngine,
  matrix : @core.SparseMatrix[Double],
) -> Result[ZeroCopyCsrImport, @core.SparseError] {
  let _ = self
  zero_copy_import_csr_managed(matrix)
}

///|
pub fn ZeroCopyPipelineEngine::import_vector_managed(
  self : ZeroCopyPipelineEngine,
  values : Array[Double],
) -> Result[ZeroCopyVectorImport, @core.SparseError] {
  let _ = self
  zero_copy_import_vector_managed(values)
}

///|
pub fn ZeroCopyPipelineEngine::import_vector_bytes(
  self : ZeroCopyPipelineEngine,
  bytes : FixedArray[Byte],
) -> Result[ZeroCopyVectorImport, @core.SparseError] {
  zero_copy_import_vector_bytes(bytes, self.workspace)
}

///|
pub fn ZeroCopyPipelineEngine::import_vector_raw(
  self : ZeroCopyPipelineEngine,
  address : UInt64,
  length : Int32,
) -> Result[ZeroCopyVectorImport, @core.SparseError] {
  zero_copy_import_vector_raw(address, length, self.workspace)
}

///|
pub fn ZeroCopyPipelineEngine::import_csr_bytes(
  self : ZeroCopyPipelineEngine,
  row_ptr_bytes : FixedArray[Byte],
  col_indices_bytes : FixedArray[Byte],
  values_bytes : FixedArray[Byte],
  rows : Int32,
  cols : Int32,
  nnz : Int32,
) -> Result[ZeroCopyCsrImport, @core.SparseError] {
  zero_copy_import_csr_bytes(
    row_ptr_bytes,
    col_indices_bytes,
    values_bytes,
    rows,
    cols,
    nnz,
    self.workspace,
  )
}

///|
pub fn ZeroCopyPipelineEngine::import_csr_raw(
  self : ZeroCopyPipelineEngine,
  row_ptr_address : UInt64,
  row_ptr_length : Int32,
  col_indices_address : UInt64,
  col_indices_length : Int32,
  values_address : UInt64,
  values_length : Int32,
  rows : Int32,
  cols : Int32,
  nnz : Int32,
) -> Result[ZeroCopyCsrImport, @core.SparseError] {
  zero_copy_import_csr_raw(
    row_ptr_address,
    row_ptr_length,
    col_indices_address,
    col_indices_length,
    values_address,
    values_length,
    rows,
    cols,
    nnz,
    self.workspace,
  )
}

///|
pub fn ZeroCopyPipelineEngine::spmv(
  self : ZeroCopyPipelineEngine,
  view : ZeroCopyCsrView,
  x : ZeroCopyVector,
  out : ZeroCopyVector,
  csr_report~ : ZeroCopyImportReport? = None,
  x_report~ : ZeroCopyImportReport? = None,
) -> Result[ZeroCopyOperationReport, @core.SparseError] {
  zero_copy_spmv_direct(self.workspace, view, x, out, csr_report~, x_report~)
}

///|
pub fn ZeroCopyPipelineEngine::dot(
  self : ZeroCopyPipelineEngine,
  x : ZeroCopyVector,
  y : ZeroCopyVector,
) -> Result[ZeroCopyScalarResult, @core.SparseError] {
  zero_copy_dot_direct(self.workspace, x, y)
}

///|
pub fn ZeroCopyPipelineEngine::norm2(
  self : ZeroCopyPipelineEngine,
  x : ZeroCopyVector,
) -> Result[ZeroCopyScalarResult, @core.SparseError] {
  zero_copy_norm2_direct(self.workspace, x)
}

///|
pub fn ZeroCopyPipelineEngine::axpy(
  self : ZeroCopyPipelineEngine,
  alpha : Double,
  x : ZeroCopyVector,
  y : ZeroCopyVector,
  out : ZeroCopyVector,
) -> Result[ZeroCopyOperationReport, @core.SparseError] {
  zero_copy_axpy_direct(self.workspace, alpha, x, y, out)
}

///|
pub fn ZeroCopyPipelineEngine::solve_pcg(
  self : ZeroCopyPipelineEngine,
  view : ZeroCopyCsrView,
  b : ZeroCopyVector,
  x_out : ZeroCopyVector,
  tol : Double,
  max_iter : Int32,
  csr_report~ : ZeroCopyImportReport? = None,
  b_report~ : ZeroCopyImportReport? = None,
) -> Result[ZeroCopySolveResult, @core.SparseError] {
  zero_copy_pcg_solve_direct(
    self.workspace,
    view,
    b,
    x_out,
    tol,
    max_iter,
    csr_report~,
    b_report~,
  )
}
