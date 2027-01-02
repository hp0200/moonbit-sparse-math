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
  mut acquire_calls : Int64
  mut reuse_hits : Int64
  mut grow_count : Int64
  mut int_allocations : Int64
  mut word_allocations : Int64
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
    acquire_calls: 0L,
    reuse_hits: 0L,
    grow_count: 0L,
    int_allocations: 0L,
    word_allocations: 0L,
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
    acquire_calls: 0L,
    reuse_hits: 0L,
    grow_count: 0L,
    int_allocations: 0L,
    word_allocations: 0L,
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
