///|

///|
pub(all) struct WorkspaceStats {
  pool : BufferPoolStats
  double_slots : Int32
  int_slots : Int32
  word_slots : Int32
  acquire_calls : Int64
  reuse_hits : Int64
  grow_count : Int64
  int_allocations : Int64
  word_allocations : Int64
}

///|
/// Reusable scratch workspace built on a `BufferPool`.
///
/// Named slots keep their arrays alive across calls.  Requesting a slot with a
/// size that fits its current capacity returns the same array instance without
/// touching the pool; only capacity growth replaces the lease.  The workspace
/// exposes concrete preparation helpers for PCG, FGMRES, BiCGSTAB and SpGEMM
/// temporary buffers, plus generic double/int/bitmap scratch slots used by
/// view conversion and portable kernels.
pub struct Workspace {
  pool : BufferPool
  double_names : Array[String]
  double_leases : Array[PooledBuffer?]
  int_names : Array[String]
  int_buffers : Array[Array[Int32]]
  word_names : Array[String]
  word_buffers : Array[Array[UInt64]]
  aligned_names : Array[String]
  aligned_blocks : Array[AlignedBlock?]
  mut acquire_calls : Int64
  mut reuse_hits : Int64
  mut grow_count : Int64
  mut int_allocations : Int64
  mut word_allocations : Int64
  mut aligned_allocations : Int64
  mut aligned_bytes_allocated : Int64
  mut aligned_live_bytes : Int64
  mut aligned_peak_live_bytes : Int64
  mut aligned_reuse_hits : Int64
}

///|
pub fn Workspace::new() -> Workspace {
  Workspace::{
    pool: BufferPool::default(),
    double_names: [],
    double_leases: [],
    int_names: [],
    int_buffers: [],
    word_names: [],
    word_buffers: [],
    aligned_names: [],
    aligned_blocks: [],
    acquire_calls: 0L,
    reuse_hits: 0L,
    grow_count: 0L,
    int_allocations: 0L,
    word_allocations: 0L,
    aligned_allocations: 0L,
    aligned_bytes_allocated: 0L,
    aligned_live_bytes: 0L,
    aligned_peak_live_bytes: 0L,
    aligned_reuse_hits: 0L,
  }
}

///|
pub fn Workspace::with_pool(pool : BufferPool) -> Workspace {
  Workspace::{
    pool,
    double_names: [],
    double_leases: [],
    int_names: [],
    int_buffers: [],
    word_names: [],
    word_buffers: [],
    aligned_names: [],
    aligned_blocks: [],
    acquire_calls: 0L,
    reuse_hits: 0L,
    grow_count: 0L,
    int_allocations: 0L,
    word_allocations: 0L,
    aligned_allocations: 0L,
    aligned_bytes_allocated: 0L,
    aligned_live_bytes: 0L,
    aligned_peak_live_bytes: 0L,
    aligned_reuse_hits: 0L,
  }
}

///|
pub fn Workspace::with_config(
  config : BufferPoolConfig,
) -> Result[Workspace, @core.SparseError] {
  let pool = match BufferPool::new(config) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(Workspace::with_pool(pool))
}

///|
pub fn Workspace::pool(self : Workspace) -> BufferPool {
  self.pool
}

///|
fn workspace_find_double_slot(self : Workspace, name : String) -> Int32 {
  for index = 0; index < self.double_names.length(); index = index + 1 {
    if self.double_names[index] == name {
      return index
    }
  }
  -1
}

///|
fn workspace_find_int_slot(self : Workspace, name : String) -> Int32 {
  for index = 0; index < self.int_names.length(); index = index + 1 {
    if self.int_names[index] == name {
      return index
    }
  }
  -1
}

///|
fn workspace_find_word_slot(self : Workspace, name : String) -> Int32 {
  for index = 0; index < self.word_names.length(); index = index + 1 {
    if self.word_names[index] == name {
      return index
    }
  }
  -1
}

///|
/// Returns a reusable double scratch array with capacity at least `length`.
/// Contents are unspecified on reuse; use `temp_doubles_zeroed` when zeros are
/// required.
pub fn Workspace::temp_doubles(
  self : Workspace,
  name : String,
  length : Int32,
) -> Result[Array[Double], @core.SparseError] {
  if length < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  self.acquire_calls = self.acquire_calls + 1
  let slot_index = workspace_find_double_slot(self, name)
  if slot_index >= 0 {
    match self.double_leases[slot_index] {
      Some(lease) =>
        if !lease.is_released() && lease.capacity() >= length {
          self.reuse_hits = self.reuse_hits + 1
          return Ok(lease.data())
        }
      None => ()
    }
    match self.double_leases[slot_index] {
      Some(old_lease) =>
        if !old_lease.is_released() {
          let _ = old_lease.release()
        }
      None => ()
    }
    let next = match self.pool.acquire(length) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    self.double_leases[slot_index] = Some(next)
    self.grow_count = self.grow_count + 1
    return Ok(next.data())
  }
  let lease = match self.pool.acquire(length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  self.double_names.push(name)
  self.double_leases.push(Some(lease))
  self.grow_count = self.grow_count + 1
  Ok(lease.data())
}

///|
pub fn Workspace::temp_doubles_zeroed(
  self : Workspace,
  name : String,
  length : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let buffer = match self.temp_doubles(name, length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index < length; index = index + 1 {
    buffer[index] = 0.0
  }
  Ok(buffer)
}

///|
/// Returns a reusable Int32 scratch array with length at least `length`.
pub fn Workspace::temp_ints(
  self : Workspace,
  name : String,
  length : Int32,
) -> Result[Array[Int32], @core.SparseError] {
  if length < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  self.acquire_calls = self.acquire_calls + 1
  let slot_index = workspace_find_int_slot(self, name)
  if slot_index >= 0 {
    if self.int_buffers[slot_index].length() >= length {
      self.reuse_hits = self.reuse_hits + 1
      return Ok(self.int_buffers[slot_index])
    }
    self.int_buffers[slot_index] = Array::make(length, 0)
    self.grow_count = self.grow_count + 1
    self.int_allocations = self.int_allocations + 1
    return Ok(self.int_buffers[slot_index])
  }
  let buffer = Array::make(length, 0)
  self.int_names.push(name)
  self.int_buffers.push(buffer)
  self.grow_count = self.grow_count + 1
  self.int_allocations = self.int_allocations + 1
  Ok(buffer)
}

///|
/// Returns a reusable UInt64 bitmap scratch array with length at least
/// `length` words.
pub fn Workspace::temp_words(
  self : Workspace,
  name : String,
  length : Int32,
) -> Result[Array[UInt64], @core.SparseError] {
  if length < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  self.acquire_calls = self.acquire_calls + 1
  let slot_index = workspace_find_word_slot(self, name)
  if slot_index >= 0 {
    if self.word_buffers[slot_index].length() >= length {
      self.reuse_hits = self.reuse_hits + 1
      return Ok(self.word_buffers[slot_index])
    }
    self.word_buffers[slot_index] = Array::make(length, 0UL)
    self.grow_count = self.grow_count + 1
    self.word_allocations = self.word_allocations + 1
    return Ok(self.word_buffers[slot_index])
  }
  let buffer = Array::make(length, 0UL)
  self.word_names.push(name)
  self.word_buffers.push(buffer)
  self.grow_count = self.grow_count + 1
  self.word_allocations = self.word_allocations + 1
  Ok(buffer)
}

///|
/// Releases all double-buffer leases held by the workspace back to its pool
/// and clears integer/bitmap scratch slots.  The workspace remains usable for
/// subsequent preparations.
pub fn Workspace::clear(self : Workspace) -> Unit {
  for index = 0; index < self.double_leases.length(); index = index + 1 {
    match self.double_leases[index] {
      Some(lease) => if !lease.is_released() { let _ = lease.release() }
      None => ()
    }
    self.double_leases[index] = None
  }
  self.double_names.clear()
  self.double_leases.clear()
  self.int_names.clear()
  self.int_buffers.clear()
  self.word_names.clear()
  self.word_buffers.clear()
  self.aligned_names.clear()
  self.aligned_blocks.clear()
  self.aligned_live_bytes = 0L
}

///|
/// Releases one named double slot, returning its buffer to the pool.
pub fn Workspace::release_slot(self : Workspace, name : String) -> Bool {
  let mut found = false
  for index = 0; index < self.double_names.length(); index = index + 1 {
    if self.double_names[index] == name {
      match self.double_leases[index] {
        Some(lease) => if !lease.is_released() { let _ = lease.release() }
        None => ()
      }
      self.double_leases[index] = None
      found = true
    }
  }
  for index = 0; index < self.int_names.length(); index = index + 1 {
    if self.int_names[index] == name {
      self.int_buffers[index] = []
      found = true
    }
  }
  for index = 0; index < self.word_names.length(); index = index + 1 {
    if self.word_names[index] == name {
      self.word_buffers[index] = []
      found = true
    }
  }
  found
}

///|
pub fn Workspace::double_slot_count(self : Workspace) -> Int32 {
  self.double_names.length()
}

///|
pub fn Workspace::int_slot_count(self : Workspace) -> Int32 {
  self.int_names.length()
}

///|
pub fn Workspace::word_slot_count(self : Workspace) -> Int32 {
  self.word_names.length()
}

///|
pub fn Workspace::stats(self : Workspace) -> WorkspaceStats {
  WorkspaceStats::{
    pool: self.pool.stats(),
    double_slots: self.double_names.length(),
    int_slots: self.int_names.length(),
    word_slots: self.word_names.length(),
    acquire_calls: self.acquire_calls,
    reuse_hits: self.reuse_hits,
    grow_count: self.grow_count,
    int_allocations: self.int_allocations,
    word_allocations: self.word_allocations,
  }
}

///|
/// Reusable PCG temporary buffers (`r`, `z`, `p`, `Ap`), all length `n`.
pub(all) struct PcgWorkspace {
  n : Int32
  r : Array[Double]
  z : Array[Double]
  p : Array[Double]
  ap : Array[Double]
}

///|
/// Preallocates or reuses the four PCG scratch vectors.
pub fn Workspace::prepare_pcg(
  self : Workspace,
  n : Int32,
) -> Result[PcgWorkspace, @core.SparseError] {
  if n < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let r = match self.temp_doubles("pcg.r", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let z = match self.temp_doubles("pcg.z", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let p = match self.temp_doubles("pcg.p", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let ap = match self.temp_doubles("pcg.ap", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(PcgWorkspace::{ n, r, z, p, ap, })
}

///|
/// Reusable FGMREs(m) temporary buffers.  `basis` and `z_basis` are flat
/// `(restart + 1) * n` arrays; `w` and `r` have length `n`.
pub(all) struct FgmresWorkspace {
  n : Int32
  restart : Int32
  basis : Array[Double]
  z_basis : Array[Double]
  w : Array[Double]
  r : Array[Double]
}

///|
/// Preallocates or reuses FGMRES(m) basis/vector scratch buffers.
pub fn Workspace::prepare_fgmres(
  self : Workspace,
  n : Int32,
  restart : Int32,
) -> Result[FgmresWorkspace, @core.SparseError] {
  if n < 0 || restart <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let basis_length = n.to_int64() * (restart.to_int64() + 1L)
  if basis_length > 2147483647L {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let total = basis_length.to_int()
  let basis = match self.temp_doubles("fgmres.basis", total) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let z_basis = match self.temp_doubles("fgmres.z_basis", total) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let w = match self.temp_doubles("fgmres.w", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let r = match self.temp_doubles("fgmres.r", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(FgmresWorkspace::{ n, restart, basis, z_basis, w, r, })
}

///|
/// Reusable BiCGSTAB temporary vectors (`r`, `r_hat`, `p`, `v`, `s`, `t`).
pub(all) struct BicgstabWorkspace {
  n : Int32
  r : Array[Double]
  r_hat : Array[Double]
  p : Array[Double]
  v : Array[Double]
  s : Array[Double]
  t : Array[Double]
}

///|
/// Preallocates or reuses BiCGSTAB scratch vectors.
pub fn Workspace::prepare_bicgstab(
  self : Workspace,
  n : Int32,
) -> Result[BicgstabWorkspace, @core.SparseError] {
  if n < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let r = match self.temp_doubles("bicgstab.r", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let r_hat = match self.temp_doubles("bicgstab.r_hat", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let p = match self.temp_doubles("bicgstab.p", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let v = match self.temp_doubles("bicgstab.v", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let s = match self.temp_doubles("bicgstab.s", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let t = match self.temp_doubles("bicgstab.t", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(BicgstabWorkspace::{ n, r, r_hat, p, v, s, t, })
}

///|
/// Reusable SpGEMM scratch: dense `acc` accumulator for one output row and
/// the touched-word bitmap.
pub(all) struct SpgemmWorkspace {
  cols : Int32
  acc : Array[Double]
  touched : Array[UInt64]
}

///|
/// Preallocates or reuses SpGEMM accumulator and bitmap buffers.
pub fn Workspace::prepare_spgemm(
  self : Workspace,
  cols : Int32,
) -> Result[SpgemmWorkspace, @core.SparseError] {
  if cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let words = (cols + 63) / 64
  let acc = match self.temp_doubles("spgemm.acc", cols) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let touched = match self.temp_words("spgemm.touched", words) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(SpgemmWorkspace::{ cols, acc, touched, })
}

///|
fn workspace_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn workspace_validate_csr_finite(
  matrix : @core.SparseMatrix[Double],
) -> Result[Unit, @core.SparseError] {
  if !@core.csr_structure_valid(matrix) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in matrix.values {
    if !workspace_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}

///|
/// Portable SpGEMM using the workspace's reusable `acc` + touched bitmap.
/// Semantics match `@ops.matmul` for finite inputs: duplicate contributions
/// are accumulated, exact zeros omitted, columns emitted in ascending order.
pub fn Workspace::spgemm_numeric(
  self : Workspace,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  match workspace_validate_csr_finite(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match workspace_validate_csr_finite(b) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let a_rows = a.row_ptr.length() - 1
  let b_rows = b.row_ptr.length() - 1
  if a_rows > 0 && a.cols != b_rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let ws = match self.prepare_spgemm(b.cols) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let acc = ws.acc
  let touched = ws.touched
  for index = 0; index < b.cols; index = index + 1 {
    acc[index] = 0.0
  }
  for index = 0; index < touched.length(); index = index + 1 {
    touched[index] = 0UL
  }
  let result_values : Array[Double] = []
  let result_cols : Array[Int32] = []
  let result_row_ptr : Array[Int32] = [0]
  for a_row = 0; a_row < a_rows; a_row = a_row + 1 {
    for a_pos = a.row_ptr[a_row]
        a_pos < a.row_ptr[a_row + 1]
        a_pos = a_pos + 1 {
      let b_row = a.col_indices[a_pos]
      let a_value = a.values[a_pos]
      for b_pos = b.row_ptr[b_row]
          b_pos < b.row_ptr[b_row + 1]
          b_pos = b_pos + 1 {
        let b_col = b.col_indices[b_pos]
        let word = b_col >> 6
        touched[word] = touched[word] | (1UL << (b_col & 63))
        acc[b_col] = acc[b_col] + a_value * b.values[b_pos]
      }
    }
    for word = 0; word < touched.length(); word = word + 1 {
      let mut bits = touched[word]
      if bits != 0UL {
        while bits != 0UL {
          let col = word * 64 + bits.ctz()
          let value = acc[col]
          if value != 0.0 {
            result_values.push(value)
            result_cols.push(col)
          }
          acc[col] = 0.0
          bits = bits & (bits - 1UL)
        }
        touched[word] = 0UL
      }
    }
    result_row_ptr.push(result_values.length())
  }
  Ok(@core.SparseMatrix::{
    values: result_values,
    col_indices: result_cols,
    row_ptr: result_row_ptr,
    cols: b.cols,
  })
}

///|
/// Reusable solver PCG scratch including the solution vector.
pub(all) struct SolverPcgWorkspace {
  n : Int32
  x : Array[Double]
  r : Array[Double]
  z : Array[Double]
  p : Array[Double]
  ap : Array[Double]
}

///|
/// Prepares or reuses the A3 zero-GC PCG scratch slots (`x`, `r`, `z`, `p`,
/// `ap`).
pub fn Workspace::prepare_solver_pcg(
  self : Workspace,
  n : Int32,
) -> Result[SolverPcgWorkspace, @core.SparseError] {
  if n < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let x = match self.temp_doubles("solver.pcg.x", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let r = match self.temp_doubles("solver.pcg.r", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let z = match self.temp_doubles("solver.pcg.z", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let p = match self.temp_doubles("solver.pcg.p", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let ap = match self.temp_doubles("solver.pcg.ap", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(SolverPcgWorkspace::{ n, x, r, z, p, ap, })
}

///|
/// Reusable GMRES/FGMRES(m) scratch with per-column basis arrays so that
/// Arnoldi operations run on whole vectors without slicing or allocating.
pub(all) struct SolverGmresWorkspace {
  n : Int32
  restart : Int32
  basis : Array[Array[Double]]
  z_basis : Array[Array[Double]]
  x : Array[Double]
  trial : Array[Double]
  w : Array[Double]
  r : Array[Double]
  ax : Array[Double]
  h : Array[Double]
  cs : Array[Double]
  sn : Array[Double]
  g : Array[Double]
  y : Array[Double]
}

///|
/// Prepares or reuses A3 zero-GC GMRES/FGMRES(m) bases, Hessenberg and
/// rotation scratch for size `n` and restart `restart`.
pub fn Workspace::prepare_solver_gmres(
  self : Workspace,
  n : Int32,
  restart : Int32,
) -> Result[SolverGmresWorkspace, @core.SparseError] {
  if n < 0 || restart <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let basis_length = n.to_int64() * (restart.to_int64() + 1L)
  let h_length = (restart.to_int64() + 1L) * restart.to_int64()
  if basis_length > 2147483647L || h_length > 2147483647L {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let basis : Array[Array[Double]] = []
  for index = 0; index <= restart; index = index + 1 {
    let row = match self.temp_doubles("solver.gmres.v.\{index}", n) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    basis.push(row)
  }
  let z_basis : Array[Array[Double]] = []
  for index = 0; index < restart; index = index + 1 {
    let row = match self.temp_doubles("solver.gmres.z.\{index}", n) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    z_basis.push(row)
  }
  let w = match self.temp_doubles("solver.gmres.w", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let r = match self.temp_doubles("solver.gmres.r", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let ax = match self.temp_doubles("solver.gmres.ax", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let trial = match self.temp_doubles("solver.gmres.trial", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let x = match self.temp_doubles("solver.gmres.x", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let h = match self.temp_doubles("solver.gmres.h", h_length.to_int()) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let cs = match self.temp_doubles("solver.gmres.cs", restart) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let sn = match self.temp_doubles("solver.gmres.sn", restart) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let g = match self.temp_doubles("solver.gmres.g", restart + 1) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let y = match self.temp_doubles("solver.gmres.y", restart) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(SolverGmresWorkspace::{
    n,
    restart,
    basis,
    z_basis,
    x,
    trial,
    w,
    r,
    ax,
    h,
    cs,
    sn,
    g,
    y,
  })
}

///|
/// Reusable right-preconditioned BiCGSTAB scratch including the solution and
/// preconditioned search vectors.
pub(all) struct PipelineBicgstabWorkspace {
  n : Int32
  x : Array[Double]
  r : Array[Double]
  r_hat : Array[Double]
  p : Array[Double]
  v : Array[Double]
  s : Array[Double]
  t : Array[Double]
  ph : Array[Double]
  sh : Array[Double]
  ax : Array[Double]
}

///|
/// Prepares or reuses the A3 zero-GC BiCGSTAB workspace.
pub fn Workspace::prepare_solver_bicgstab(
  self : Workspace,
  n : Int32,
) -> Result[PipelineBicgstabWorkspace, @core.SparseError] {
  if n < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let names = [
    "solver.bicgstab.x", "solver.bicgstab.r", "solver.bicgstab.r_hat", "solver.bicgstab.p",
    "solver.bicgstab.v", "solver.bicgstab.s", "solver.bicgstab.t", "solver.bicgstab.ph",
    "solver.bicgstab.sh", "solver.bicgstab.ax",
  ]
  let buffers : Array[Array[Double]] = []
  for name in names {
    let buffer = match self.temp_doubles(name, n) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    buffers.push(buffer)
  }
  Ok(PipelineBicgstabWorkspace::{
    n,
    x: buffers[0],
    r: buffers[1],
    r_hat: buffers[2],
    p: buffers[3],
    v: buffers[4],
    s: buffers[5],
    t: buffers[6],
    ph: buffers[7],
    sh: buffers[8],
    ax: buffers[9],
  })
}

///|
/// Reusable TFQMR scratch vectors.
pub(all) struct PipelineTfqmrWorkspace {
  n : Int32
  x : Array[Double]
  rstar : Array[Double]
  u : Array[Double]
  w : Array[Double]
  uhat : Array[Double]
  v : Array[Double]
  d : Array[Double]
  ax : Array[Double]
  u_next : Array[Double]
  tmp_u : Array[Double]
  tmp_v : Array[Double]
  au : Array[Double]
}

///|
/// Prepares or reuses the A3 zero-GC TFQMR workspace.
pub fn Workspace::prepare_solver_tfqmr(
  self : Workspace,
  n : Int32,
) -> Result[PipelineTfqmrWorkspace, @core.SparseError] {
  if n < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let names = [
    "solver.tfqmr.x", "solver.tfqmr.rstar", "solver.tfqmr.u", "solver.tfqmr.w", "solver.tfqmr.uhat",
    "solver.tfqmr.v", "solver.tfqmr.d", "solver.tfqmr.ax", "solver.tfqmr.u_next",
    "solver.tfqmr.tmp_u", "solver.tfqmr.tmp_v", "solver.tfqmr.au",
  ]
  let buffers : Array[Array[Double]] = []
  for name in names {
    let buffer = match self.temp_doubles(name, n) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    buffers.push(buffer)
  }
  Ok(PipelineTfqmrWorkspace::{
    n,
    x: buffers[0],
    rstar: buffers[1],
    u: buffers[2],
    w: buffers[3],
    uhat: buffers[4],
    v: buffers[5],
    d: buffers[6],
    ax: buffers[7],
    u_next: buffers[8],
    tmp_u: buffers[9],
    tmp_v: buffers[10],
    au: buffers[11],
  })
}

///|
/// Reusable history buffer for per-iteration residual records.
pub(all) struct SolverHistoryWorkspace {
  capacity : Int32
  residuals : Array[Double]
}

///|
/// Prepares or reuses a residual-history buffer capable of holding
/// `max_iter + 1` records (initial residual plus one per iteration).
pub fn Workspace::prepare_solver_history(
  self : Workspace,
  max_iter : Int32,
) -> Result[SolverHistoryWorkspace, @core.SparseError] {
  if max_iter < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let capacity = max_iter + 1
  let residuals = match
    self.temp_doubles("solver.history.residuals", capacity) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(SolverHistoryWorkspace::{ capacity, residuals, })
}

///|
pub(all) struct WorkspaceAlignedStats {
  allocations : Int64
  bytes_allocated : Int64
  live_bytes : Int64
  peak_live_bytes : Int64
  reuse_hits : Int64
}

///|
fn workspace_find_aligned_slot(self : Workspace, name : String) -> Int32 {
  for index = 0; index < self.aligned_names.length(); index = index + 1 {
    if self.aligned_names[index] == name {
      return index
    }
  }
  -1
}

///|
/// Returns a reusable 64-byte-aligned `AlignedBlock` slot. On native targets
/// the block is verified by the pointer alignment probe; other targets report
/// the explicit logical chunk fallback from `AlignedBlock`.
pub fn Workspace::temp_aligned_block(
  self : Workspace,
  name : String,
  length : Int32,
) -> Result[AlignedBlock, @core.SparseError] {
  if length < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  self.acquire_calls = self.acquire_calls + 1
  let slot_index = workspace_find_aligned_slot(self, name)
  if slot_index >= 0 {
    match self.aligned_blocks[slot_index] {
      Some(block) => {
        if block.length() >= length {
          self.reuse_hits = self.reuse_hits + 1L
          self.aligned_reuse_hits = self.aligned_reuse_hits + 1L
          return Ok(block)
        }
        let next = match AlignedBlock::new(length) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        let old_bytes = block.capacity().to_int64() * 8L
        let new_bytes = next.capacity().to_int64() * 8L
        self.aligned_live_bytes = self.aligned_live_bytes -
          old_bytes +
          new_bytes
        if self.aligned_live_bytes > self.aligned_peak_live_bytes {
          self.aligned_peak_live_bytes = self.aligned_live_bytes
        }
        self.aligned_allocations = self.aligned_allocations + 1L
        self.aligned_bytes_allocated = self.aligned_bytes_allocated + new_bytes
        self.aligned_blocks[slot_index] = Some(next)
        self.grow_count = self.grow_count + 1L
        return Ok(next)
      }
      None => ()
    }
  }
  let block = match AlignedBlock::new(length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let bytes = block.capacity().to_int64() * 8L
  if slot_index >= 0 {
    self.aligned_blocks[slot_index] = Some(block)
  } else {
    self.aligned_names.push(name)
    self.aligned_blocks.push(Some(block))
  }
  self.aligned_allocations = self.aligned_allocations + 1L
  self.aligned_bytes_allocated = self.aligned_bytes_allocated + bytes
  self.aligned_live_bytes = self.aligned_live_bytes + bytes
  if self.aligned_live_bytes > self.aligned_peak_live_bytes {
    self.aligned_peak_live_bytes = self.aligned_live_bytes
  }
  self.grow_count = self.grow_count + 1L
  Ok(block)
}

///|
pub fn Workspace::aligned_slot_count(self : Workspace) -> Int32 {
  self.aligned_names.length()
}

///|
pub fn Workspace::aligned_stats(self : Workspace) -> WorkspaceAlignedStats {
  WorkspaceAlignedStats::{
    allocations: self.aligned_allocations,
    bytes_allocated: self.aligned_bytes_allocated,
    live_bytes: self.aligned_live_bytes,
    peak_live_bytes: self.aligned_peak_live_bytes,
    reuse_hits: self.aligned_reuse_hits,
  }
}

///|
/// Resets the pool's peak live-byte watermark so subsequent pipeline reports
/// measure only allocations made after this call.
pub fn Workspace::reset_peak_memory(self : Workspace) -> Unit {
  self.pool.reset_peak_live_bytes()
  self.aligned_peak_live_bytes = self.aligned_live_bytes
}
