///|
/// Ordering algorithms whose permutation results can be cached in
/// `SymbolicPlan`.
pub(all) enum OrderingAlgorithm {
  Rcm
  MinimumDegree
  Amd
  Colamd
}

///|
/// Symbolic preconditioner kinds cached in `SymbolicPlan`.
pub(all) enum PreconditionerSymbolicKind {
  ILU0
  IC0
  ILUT
  SSOR
  Polynomial
  BlockJacobi
}

///|
/// Structural SpGEMM pattern (`A * B`).  The pattern is the structural union
/// of `B` row patterns reachable from each row of `A`; no numeric cancellation
/// is applied.
pub(all) struct SpgemmSymbolicPattern {
  rows : Int32
  cols : Int32
  row_ptr : Array[Int32]
  col_indices : Array[Int32]
  nnz : Int32
}

///|
/// Cached symbolic Cholesky factor pattern and its stored-entry count.
pub(all) struct CholeskySymbolicPlan {
  n : Int32
  factor_nnz : Int32
  row_ptr : Array[Int32]
  col_indices : Array[Int32]
}

///|
/// Cached symbolic LU pattern for natural-order Gaussian elimination with row
/// pivoting.  `l_row_ptr/l_col_indices` store the strict lower pattern and
/// `u_row_ptr/u_col_indices` store the upper pattern including the diagonal.
pub(all) struct LuSymbolicPlan {
  n : Int32
  l_row_ptr : Array[Int32]
  l_col_indices : Array[Int32]
  u_row_ptr : Array[Int32]
  u_col_indices : Array[Int32]
  factor_nnz : Int32
}

///|
/// Cached symbolic/preparation plan for preconditioners.  `row_ptr` and
/// `col_indices` hold the normalized base pattern; `factor_pattern_nnz`
/// records the symbolic/preconditioner factor size produced for the requested
/// kind and parameters.
pub(all) struct PreconditionerSymbolicPlan {
  kind : PreconditionerSymbolicKind
  n : Int32
  base_pattern_nnz : Int32
  factor_pattern_nnz : Int32
  row_ptr : Array[Int32]
  col_indices : Array[Int32]
  fill_limit : Int32
  drop_tolerance : Double
  block_size : Int32
}

///|
pub(all) struct SymbolicPlanStats {
  spgemm_entries : Int32
  elimination_tree_entries : Int32
  cholesky_entries : Int32
  lu_entries : Int32
  preconditioner_entries : Int32
  ordering_entries : Int32
  hits : Int64
  misses : Int64
  total_entries : Int32
}

///|
/// Reusable symbolic plan cache keyed by matrix structural fingerprints and
/// plan parameters.  A hit increments `hits` and returns a defensive copy of
/// cached arrays; a miss computes and stores the real plan, increments
/// `misses`.
pub struct SymbolicPlan {
  spgemm_cache : Map[String, SpgemmSymbolicPattern]
  elimination_tree_cache : Map[String, Array[Int32]]
  cholesky_cache : Map[String, CholeskySymbolicPlan]
  lu_cache : Map[String, LuSymbolicPlan]
  preconditioner_cache : Map[String, PreconditionerSymbolicPlan]
  ordering_cache : Map[String, Array[Int32]]
  mut hits : Int64
  mut misses : Int64
}

///|
pub fn SymbolicPlan::new() -> SymbolicPlan {
  SymbolicPlan::{
    spgemm_cache: Map([]),
    elimination_tree_cache: Map([]),
    cholesky_cache: Map([]),
    lu_cache: Map([]),
    preconditioner_cache: Map([]),
    ordering_cache: Map([]),
    hits: 0L,
    misses: 0L,
  }
}

///|
pub fn SymbolicPlan::default() -> SymbolicPlan {
  SymbolicPlan::new()
}

///|
/// Clears all cached plans and resets hit/miss counters.
pub fn SymbolicPlan::clear(self : SymbolicPlan) -> Unit {
  self.spgemm_cache.clear()
  self.elimination_tree_cache.clear()
  self.cholesky_cache.clear()
  self.lu_cache.clear()
  self.preconditioner_cache.clear()
  self.ordering_cache.clear()
  self.hits = 0L
  self.misses = 0L
}

///|
pub fn SymbolicPlan::stats(self : SymbolicPlan) -> SymbolicPlanStats {
  let total = self.spgemm_cache.length() +
    self.elimination_tree_cache.length() +
    self.cholesky_cache.length() +
    self.lu_cache.length() +
    self.preconditioner_cache.length() +
    self.ordering_cache.length()
  SymbolicPlanStats::{
    spgemm_entries: self.spgemm_cache.length(),
    elimination_tree_entries: self.elimination_tree_cache.length(),
    cholesky_entries: self.cholesky_cache.length(),
    lu_entries: self.lu_cache.length(),
    preconditioner_entries: self.preconditioner_cache.length(),
    ordering_entries: self.ordering_cache.length(),
    hits: self.hits,
    misses: self.misses,
    total_entries: total,
  }
}

///|
pub fn runtime_spgemm_symbolic_pattern(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[SpgemmSymbolicPattern, @core.SparseError] {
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
  let words = (b_cols + 63) / 64
  let touched : Array[UInt64] = Array::make(words, 0UL)
  let row_ptr : Array[Int32] = [0]
  let col_indices : Array[Int32] = []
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
    let row_start = col_indices.length()
    for word = 0; word < words; word = word + 1 {
      let mut bits = touched[word]
      if bits != 0UL {
        while bits != 0UL {
          let col = word * 64 + bits.ctz()
          col_indices.push(col)
          bits = bits & (bits - 1UL)
        }
        touched[word] = 0UL
      }
    }
    let row_nnz = col_indices.length() - row_start
    row_ptr.push(row_ptr[row_ptr.length() - 1] + row_nnz)
  }
  Ok(SpgemmSymbolicPattern::{
    rows: a_rows,
    cols: b_cols,
    row_ptr,
    col_indices,
    nnz: col_indices.length(),
  })
}

///|
fn symbolic_plan_copy_spgemm(
  pattern : SpgemmSymbolicPattern,
) -> SpgemmSymbolicPattern {
  SpgemmSymbolicPattern::{
    rows: pattern.rows,
    cols: pattern.cols,
    row_ptr: pattern.row_ptr.copy(),
    col_indices: pattern.col_indices.copy(),
    nnz: pattern.nnz,
  }
}

///|
fn symbolic_plan_spgemm_key(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> String {
  "spgemm:\{a.row_ptr.length() - 1}x\{a.cols}:\{runtime_matrix_structural_fingerprint(a)}:\{b.row_ptr.length() - 1}x\{b.cols}:\{runtime_matrix_structural_fingerprint(b)}"
}

///|
/// Returns the cached structural SpGEMM pattern, computing it on a miss.
pub fn SymbolicPlan::spgemm_pattern(
  self : SymbolicPlan,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[SpgemmSymbolicPattern, @core.SparseError] {
  let key = symbolic_plan_spgemm_key(a, b)
  match self.spgemm_cache.get(key) {
    Some(cached) => {
      self.hits = self.hits + 1
      Ok(symbolic_plan_copy_spgemm(cached))
    }
    None => {
      let pattern = match runtime_spgemm_symbolic_pattern(a, b) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      self.misses = self.misses + 1
      self.spgemm_cache.set(key, symbolic_plan_copy_spgemm(pattern))
      Ok(pattern)
    }
  }
}

///|
fn symbolic_plan_cholesky_key(
  a : @core.SparseMatrix[Double],
  ordered : Bool,
) -> String {
  "cholesky:\{ordered}:\{a.row_ptr.length() - 1}x\{a.cols}:\{runtime_matrix_structural_fingerprint(a)}"
}

///|
/// Computes/caches the elimination tree using `@solvers.build_elimination_tree`.
pub fn SymbolicPlan::elimination_tree(
  self : SymbolicPlan,
  a : @core.SparseMatrix[Double],
) -> Result[Array[Int32], @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let rows = a.row_ptr.length() - 1
  if rows != a.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let key = "etree:\{rows}x\{a.cols}:\{runtime_matrix_structural_fingerprint(a)}"
  match self.elimination_tree_cache.get(key) {
    Some(cached) => {
      self.hits = self.hits + 1
      Ok(cached.copy())
    }
    None => {
      let tree = @solvers.build_elimination_tree(a)
      if rows > 0 && tree.length() != rows {
        return Err(@core.SparseError::DimensionMismatch)
      }
      self.misses = self.misses + 1
      self.elimination_tree_cache.set(key, tree.copy())
      Ok(tree)
    }
  }
}

///|
fn symbolic_plan_copy_cholesky(
  plan : CholeskySymbolicPlan,
) -> CholeskySymbolicPlan {
  CholeskySymbolicPlan::{
    n: plan.n,
    factor_nnz: plan.factor_nnz,
    row_ptr: plan.row_ptr.copy(),
    col_indices: plan.col_indices.copy(),
  }
}

///|
/// Computes/caches the symbolic Cholesky factor pattern via
/// `@solvers.symbolic_cholesky`.
pub fn SymbolicPlan::cholesky_pattern(
  self : SymbolicPlan,
  a : @core.SparseMatrix[Double],
  ordered~ : Bool = false,
) -> Result[CholeskySymbolicPlan, @core.SparseError] {
  let key = symbolic_plan_cholesky_key(a, ordered)
  match self.cholesky_cache.get(key) {
    Some(cached) => {
      self.hits = self.hits + 1
      Ok(symbolic_plan_copy_cholesky(cached))
    }
    None => {
      let pattern = match @solvers.symbolic_cholesky(a, ordered~) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let n = pattern.row_ptr.length() - 1
      let plan = CholeskySymbolicPlan::{
        n,
        factor_nnz: pattern.col_indices.length(),
        row_ptr: pattern.row_ptr.copy(),
        col_indices: pattern.col_indices.copy(),
      }
      self.misses = self.misses + 1
      self.cholesky_cache.set(key, symbolic_plan_copy_cholesky(plan))
      Ok(plan)
    }
  }
}

///|
fn symbolic_plan_normalized_rows(
  a : @core.SparseMatrix[Double],
) -> Array[Array[Int32]] {
  let n = a.row_ptr.length() - 1
  let rows : Array[Array[Int32]] = []
  for row = 0; row < n; row = row + 1 {
    let entries : Array[Int32] = []
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      if a.values[position] != 0.0 {
        entries.push(a.col_indices[position])
      }
    }
    entries.sort_by((left, right) => left.compare(right))
    let unique : Array[Int32] = []
    for col in entries {
      if unique.length() == 0 || unique[unique.length() - 1] != col {
        unique.push(col)
      }
    }
    rows.push(unique)
  }
  rows
}

///|
fn symbolic_plan_contains_sorted(values : Array[Int32], target : Int32) -> Bool {
  let mut low = 0
  let mut high = values.length() - 1
  while low <= high {
    let middle = low + (high - low) / 2
    let value = values[middle]
    if value == target {
      return true
    }
    if value < target {
      low = middle + 1
    } else {
      high = middle - 1
    }
  }
  false
}

///|
fn symbolic_plan_merge_sorted(
  base : Array[Int32],
  additions : Array[Int32],
  skip_col : Int32,
) -> Array[Int32] {
  let result : Array[Int32] = []
  let mut i = 0
  let mut j = 0
  while i < base.length() || j < additions.length() {
    let next = if i >= base.length() {
      additions[j]
    } else if j >= additions.length() {
      base[i]
    } else if base[i] <= additions[j] {
      base[i]
    } else {
      additions[j]
    }
    if next == skip_col {
      if i < base.length() && base[i] == next {
        i = i + 1
      }
      if j < additions.length() && additions[j] == next {
        j = j + 1
      }
      continue
    }
    if result.length() == 0 || result[result.length() - 1] != next {
      result.push(next)
    }
    if i < base.length() && base[i] == next {
      i = i + 1
    }
    if j < additions.length() && additions[j] == next {
      j = j + 1
    }
  }
  result
}

///|
fn symbolic_plan_copy_lu(plan : LuSymbolicPlan) -> LuSymbolicPlan {
  LuSymbolicPlan::{
    n: plan.n,
    l_row_ptr: plan.l_row_ptr.copy(),
    l_col_indices: plan.l_col_indices.copy(),
    u_row_ptr: plan.u_row_ptr.copy(),
    u_col_indices: plan.u_col_indices.copy(),
    factor_nnz: plan.factor_nnz,
  }
}

///|
fn symbolic_plan_lu_compute(
  a : @core.SparseMatrix[Double],
) -> Result[LuSymbolicPlan, @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let n = a.row_ptr.length() - 1
  if n != a.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = symbolic_plan_normalized_rows(a)
  let row_perm : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    row_perm.push(i)
  }
  let l_rows : Array[Array[Int32]] = []
  for _i = 0; _i < n; _i = _i + 1 {
    l_rows.push([])
  }
  let u_rows : Array[Array[Int32]] = []
  for k = 0; k < n; k = k + 1 {
    let mut pivot = -1
    for candidate = k; candidate < n; candidate = candidate + 1 {
      if symbolic_plan_contains_sorted(rows[candidate], k) {
        pivot = candidate
        break
      }
    }
    if pivot < 0 {
      return Err(@core.SparseError::StructuralSingular)
    }
    if pivot != k {
      let swap_row = rows[k]
      rows[k] = rows[pivot]
      rows[pivot] = swap_row
      let old_perm = row_perm[k]
      row_perm[k] = row_perm[pivot]
      row_perm[pivot] = old_perm
    }
    let upper : Array[Int32] = []
    for col in rows[k] {
      if col >= k {
        upper.push(col)
      }
    }
    u_rows.push(upper)
    for i = k + 1; i < n; i = i + 1 {
      if symbolic_plan_contains_sorted(rows[i], k) {
        l_rows[i].push(k)
        rows[i] = symbolic_plan_merge_sorted(rows[i], upper, k)
      }
    }
  }
  let l_row_ptr : Array[Int32] = [0]
  let l_col_indices : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    for col in l_rows[i] {
      l_col_indices.push(col)
    }
    l_row_ptr.push(l_col_indices.length())
  }
  let u_row_ptr : Array[Int32] = [0]
  let u_col_indices : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    for col in u_rows[i] {
      u_col_indices.push(col)
    }
    u_row_ptr.push(u_col_indices.length())
  }
  Ok(LuSymbolicPlan::{
    n,
    l_row_ptr,
    l_col_indices,
    u_row_ptr,
    u_col_indices,
    factor_nnz: l_col_indices.length() + u_col_indices.length(),
  })
}

///|
/// Computes/caches a symbolic LU pattern under natural row order with
/// symbolic row pivoting.
pub fn SymbolicPlan::lu_pattern(
  self : SymbolicPlan,
  a : @core.SparseMatrix[Double],
) -> Result[LuSymbolicPlan, @core.SparseError] {
  let key = "lu:\{a.row_ptr.length() - 1}x\{a.cols}:\{runtime_matrix_structural_fingerprint(a)}"
  match self.lu_cache.get(key) {
    Some(cached) => {
      self.hits = self.hits + 1
      Ok(symbolic_plan_copy_lu(cached))
    }
    None => {
      let plan = match symbolic_plan_lu_compute(a) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      self.misses = self.misses + 1
      self.lu_cache.set(key, symbolic_plan_copy_lu(plan))
      Ok(plan)
    }
  }
}

///|
fn symbolic_plan_copy_preconditioner(
  plan : PreconditionerSymbolicPlan,
) -> PreconditionerSymbolicPlan {
  PreconditionerSymbolicPlan::{
    kind: plan.kind,
    n: plan.n,
    base_pattern_nnz: plan.base_pattern_nnz,
    factor_pattern_nnz: plan.factor_pattern_nnz,
    row_ptr: plan.row_ptr.copy(),
    col_indices: plan.col_indices.copy(),
    fill_limit: plan.fill_limit,
    drop_tolerance: plan.drop_tolerance,
    block_size: plan.block_size,
  }
}

///|
fn symbolic_plan_preconditioner_compute(
  a : @core.SparseMatrix[Double],
  kind : PreconditionerSymbolicKind,
  fill_limit : Int32,
  drop_tolerance : Double,
  block_size : Int32,
) -> Result[PreconditionerSymbolicPlan, @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let n = a.row_ptr.length() - 1
  if n != a.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if fill_limit < 0 || (block_size <= 0 && kind is BlockJacobi) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = symbolic_plan_normalized_rows(a)
  let base_row_ptr : Array[Int32] = [0]
  let base_col_indices : Array[Int32] = []
  let mut has_diagonal = true
  let mut lower_nnz = 0
  for row = 0; row < n; row = row + 1 {
    let mut diagonal_found = false
    for col in rows[row] {
      base_col_indices.push(col)
      if col == row {
        diagonal_found = true
      }
      if col <= row {
        lower_nnz = lower_nnz + 1
      }
    }
    if !diagonal_found {
      has_diagonal = false
    }
    base_row_ptr.push(base_col_indices.length())
  }
  let base_nnz = base_col_indices.length()
  let factor_nnz = match kind {
    ILU0 => {
      if !has_diagonal {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      base_nnz
    }
    IC0 => {
      if !has_diagonal {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      lower_nnz
    }
    ILUT => {
      let preconditioner = match
        @solvers.ILUTPreconditioner::from_matrix(a, fill_limit, drop_tolerance) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      preconditioner.factor_nnz()
    }
    BlockJacobi => {
      let bsr = match @core.csr_to_bsr_checked(a, block_size) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      bsr.blocks.length() * block_size * block_size
    }
    SSOR | Polynomial => base_nnz
  }
  Ok(PreconditionerSymbolicPlan::{
    kind,
    n,
    base_pattern_nnz: base_nnz,
    factor_pattern_nnz: factor_nnz,
    row_ptr: base_row_ptr,
    col_indices: base_col_indices,
    fill_limit,
    drop_tolerance,
    block_size,
  })
}

///|
/// Computes/caches a symbolic/preparation plan for a preconditioner kind.
pub fn SymbolicPlan::preconditioner_pattern(
  self : SymbolicPlan,
  a : @core.SparseMatrix[Double],
  kind : PreconditionerSymbolicKind,
  fill_limit~ : Int32 = 5,
  drop_tolerance~ : Double = 0.01,
  block_size~ : Int32 = 8,
) -> Result[PreconditionerSymbolicPlan, @core.SparseError] {
  let kind_tag = match kind {
    ILU0 => "ilu0"
    IC0 => "ic0"
    ILUT => "ilut"
    SSOR => "ssor"
    Polynomial => "poly"
    BlockJacobi => "block"
  }
  let key = "precond:\{kind_tag}:\{fill_limit}:\{drop_tolerance}:\{block_size}:\{a.row_ptr.length() - 1}x\{a.cols}:\{runtime_matrix_structural_fingerprint(a)}"
  match self.preconditioner_cache.get(key) {
    Some(cached) => {
      self.hits = self.hits + 1
      Ok(symbolic_plan_copy_preconditioner(cached))
    }
    None => {
      let plan = match
        symbolic_plan_preconditioner_compute(
          a, kind, fill_limit, drop_tolerance, block_size,
        ) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      self.misses = self.misses + 1
      self.preconditioner_cache.set(
        key,
        symbolic_plan_copy_preconditioner(plan),
      )
      Ok(plan)
    }
  }
}

///|
fn symbolic_plan_ordering_tag(algorithm : OrderingAlgorithm) -> String {
  match algorithm {
    Rcm => "rcm"
    MinimumDegree => "min_degree"
    Amd => "amd"
    Colamd => "colamd"
  }
}

///|
/// Computes/caches a permutation ordering result.
pub fn SymbolicPlan::ordering(
  self : SymbolicPlan,
  a : @core.SparseMatrix[Double],
  algorithm : OrderingAlgorithm,
) -> Result[Array[Int32], @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let rows = a.row_ptr.length() - 1
  let key = "ordering:\{symbolic_plan_ordering_tag(algorithm)}:\{rows}x\{a.cols}:\{runtime_matrix_structural_fingerprint(a)}"
  match self.ordering_cache.get(key) {
    Some(cached) => {
      self.hits = self.hits + 1
      Ok(cached.copy())
    }
    None => {
      let permutation = match algorithm {
        Rcm => {
          if rows != a.cols {
            return Err(@core.SparseError::DimensionMismatch)
          }
          let perm = @core.rcm_ordering(a)
          if rows > 0 && perm.length() != rows {
            return Err(@core.SparseError::DimensionMismatch)
          }
          perm
        }
        MinimumDegree => {
          if rows != a.cols {
            return Err(@core.SparseError::DimensionMismatch)
          }
          let ordering = match @core.minimum_degree_ordering(a) {
            Ok(value) => value
            Err(error) => return Err(error)
          }
          ordering.permutation
        }
        Amd => {
          if rows != a.cols {
            return Err(@core.SparseError::DimensionMismatch)
          }
          let ordering = match @core.approximate_minimum_degree_ordering(a) {
            Ok(value) => value
            Err(error) => return Err(error)
          }
          ordering.permutation
        }
        Colamd => {
          let ordering = match @core.colamd_ordering(a) {
            Ok(value) => value
            Err(error) => return Err(error)
          }
          ordering.permutation
        }
      }
      self.misses = self.misses + 1
      self.ordering_cache.set(key, permutation.copy())
      Ok(permutation)
    }
  }
}
