///|
const MAX_FFI_DIM : Int32 = 10000000

///|
const MAX_FFI_NNZ : Int32 = 100000000

///|
fn ffi_error_status(error : @core.SparseError) -> Int32 {
  match error {
    @core.SparseError::DimensionMismatch => 1
    _ => 2
  }
}

///|
fn ffi_validate_csr(
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  row_ptr : Array[Int32],
  col_indices : Array[Int32],
  values : Array[Double],
) -> Result[@core.SparseMatrix[Double], Int32] {
  if rows <= 0 || rows > MAX_FFI_DIM || cols <= 0 || cols > MAX_FFI_DIM {
    return Err(1)
  }
  if nnz < 0 || nnz > MAX_FFI_NNZ {
    return Err(1)
  }
  if row_ptr.length() != rows + 1 ||
    col_indices.length() != nnz ||
    values.length() != nnz {
    return Err(1)
  }
  if row_ptr[0] != 0 || row_ptr[rows] != nnz {
    return Err(1)
  }
  for index = 0; index < rows; index = index + 1 {
    let start = row_ptr[index]
    let end = row_ptr[index + 1]
    if start < 0 || end < start || end > nnz {
      return Err(1)
    }
  }
  for position = 0; position < nnz; position = position + 1 {
    let col = col_indices[position]
    if col < 0 || col >= cols {
      return Err(1)
    }
    let value = values[position]
    if value.is_nan() || value.is_inf() {
      return Err(2)
    }
  }
  Ok(@core.SparseMatrix::{ values, col_indices, row_ptr })
}

///|
fn ffi_run_spmv(
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  row_ptr : Array[Int32],
  col_indices : Array[Int32],
  values : Array[Double],
  x : Array[Double],
) -> Result[Array[Double], Int32] {
  let matrix = match
    ffi_validate_csr(rows, cols, nnz, row_ptr, col_indices, values) {
    Ok(matrix) => matrix
    Err(status) => return Err(status)
  }
  if x.length() != cols {
    return Err(1)
  }
  for value in x {
    if value.is_nan() || value.is_inf() {
      return Err(2)
    }
  }
  match @core.spmv(matrix, x) {
    Ok(result) => {
      for value in result {
        if value.is_nan() || value.is_inf() {
          return Err(2)
        }
      }
      Ok(result)
    }
    Err(error) => Err(ffi_error_status(error))
  }
}

///|
fn ffi_run_pcg(
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  row_ptr : Array[Int32],
  col_indices : Array[Int32],
  values : Array[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], Int32] {
  let matrix = match
    ffi_validate_csr(rows, cols, nnz, row_ptr, col_indices, values) {
    Ok(matrix) => matrix
    Err(status) => return Err(status)
  }
  if rows != cols || b.length() != rows {
    return Err(1)
  }
  if tol <= 0.0 || tol.is_nan() || tol.is_inf() || max_iter <= 0 {
    return Err(1)
  }
  for value in b {
    if value.is_nan() || value.is_inf() {
      return Err(2)
    }
  }
  match @solvers.pcg_solve(matrix, b, tol, max_iter) {
    Ok(result) => {
      for value in result {
        if value.is_nan() || value.is_inf() {
          return Err(2)
        }
      }
      Ok(result)
    }
    Err(_) => Err(2)
  }
}

///|
#cfg(target = "native")
#external
type RawPtr

///|
#cfg(target = "native")
extern "C" fn native_load_i32(ptr : RawPtr, index : Int32) -> Int32 =
  "moonbit_sparse_ffi_load_i32"

///|
#cfg(target = "native")
extern "C" fn native_load_f64(ptr : RawPtr, index : Int32) -> Double =
  "moonbit_sparse_ffi_load_f64"

///|
#cfg(target = "native")
extern "C" fn native_store_f64(
  ptr : RawPtr,
  index : Int32,
  value : Double,
) -> Unit = "moonbit_sparse_ffi_store_f64"

///|
#cfg(target = "native")
fn native_read_i32_array(ptr : RawPtr, length : Int32) -> Array[Int32] {
  let result = Array::make(length, 0)
  for index = 0; index < length; index = index + 1 {
    result[index] = native_load_i32(ptr, index)
  }
  result
}

///|
#cfg(target = "native")
fn native_read_f64_array(ptr : RawPtr, length : Int32) -> Array[Double] {
  let result = Array::make(length, 0.0)
  for index = 0; index < length; index = index + 1 {
    result[index] = native_load_f64(ptr, index)
  }
  result
}

///|
#cfg(target = "native")
fn native_write_f64_array(
  ptr : RawPtr,
  values : Array[Double],
) -> Unit {
  for index = 0; index < values.length(); index = index + 1 {
    native_store_f64(ptr, index, values[index])
  }
}

///|
#cfg(target = "native")
#export_name("mbt_spmv_f64")
pub fn native_spmv(
  rows : Int32,
  cols : Int32,
  row_ptr : RawPtr,
  nnz : Int32,
  col_indices : RawPtr,
  values : RawPtr,
  x : RawPtr,
  y_out : RawPtr,
) -> Int32 {
  if rows <= 0 || rows > MAX_FFI_DIM || cols <= 0 || cols > MAX_FFI_DIM {
    return 1
  }
  if nnz < 0 || nnz > MAX_FFI_NNZ {
    return 1
  }
  let row_ptr_values = native_read_i32_array(row_ptr, rows + 1)
  let col_values = native_read_i32_array(col_indices, nnz)
  let matrix_values = native_read_f64_array(values, nnz)
  let x_values = native_read_f64_array(x, cols)
  match ffi_run_spmv(
    rows, cols, nnz, row_ptr_values, col_values, matrix_values, x_values,
  ) {
    Ok(result) => {
      native_write_f64_array(y_out, result)
      0
    }
    Err(status) => status
  }
}

///|
#cfg(target = "native")
#export_name("mbt_pcg_solve_f64")
pub fn native_pcg_solve(
  rows : Int32,
  cols : Int32,
  row_ptr : RawPtr,
  nnz : Int32,
  col_indices : RawPtr,
  values : RawPtr,
  b : RawPtr,
  tol : Double,
  max_iter : Int32,
  x_out : RawPtr,
) -> Int32 {
  if rows <= 0 || rows > MAX_FFI_DIM || cols <= 0 || cols > MAX_FFI_DIM {
    return 1
  }
  if nnz < 0 || nnz > MAX_FFI_NNZ {
    return 1
  }
  let row_ptr_values = native_read_i32_array(row_ptr, rows + 1)
  let col_values = native_read_i32_array(col_indices, nnz)
  let matrix_values = native_read_f64_array(values, nnz)
  let b_values = native_read_f64_array(b, rows)
  match ffi_run_pcg(
    rows,
    cols,
    nnz,
    row_ptr_values,
    col_values,
    matrix_values,
    b_values,
    tol,
    max_iter,
  ) {
    Ok(result) => {
      native_write_f64_array(x_out, result)
      0
    }
    Err(status) => status
  }
}

///|
#cfg(target = "wasm")
extern "wasm" fn wasm_load_i32(address : Int32) -> Int32 =
  #|(func (param i32) (result i32) (i32.load (local.get 0)))

///|
#cfg(target = "wasm")
extern "wasm" fn wasm_load_f64(address : Int32) -> Double =
  #|(func (param i32) (result f64) (f64.load (local.get 0)))

///|
#cfg(target = "wasm")
extern "wasm" fn wasm_store_f64(address : Int32, value : Double) =
  #|(func (param i32 f64) (f64.store (local.get 0) (local.get 1)))

///|
#cfg(target = "wasm")
extern "wasm" fn wasm_memory_grow(delta : Int32) -> Int32 =
  #|(func (param i32) (result i32) (memory.grow (local.get 0)))

///|
#cfg(target = "wasm")
extern "wasm" fn wasm_memory_size() -> Int32 =
  #|(func (result i32) (memory.size))

///|
#cfg(target = "wasm")
fn wasm_read_i32_array(ptr : Int32, length : Int32) -> Array[Int32] {
  let result = Array::make(length, 0)
  for index = 0; index < length; index = index + 1 {
    result[index] = wasm_load_i32(ptr + index * 4)
  }
  result
}

///|
#cfg(target = "wasm")
fn wasm_read_f64_array(ptr : Int32, length : Int32) -> Array[Double] {
  let result = Array::make(length, 0.0)
  for index = 0; index < length; index = index + 1 {
    result[index] = wasm_load_f64(ptr + index * 8)
  }
  result
}

///|
#cfg(target = "wasm")
fn wasm_write_f64_array(ptr : Int32, values : Array[Double]) -> Unit {
  for index = 0; index < values.length(); index = index + 1 {
    wasm_store_f64(ptr + index * 8, values[index])
  }
}

///|
#cfg(target = "wasm")
#export_name("moonbit_alloc")
pub fn wasm_alloc(byte_count : Int32) -> Int32 {
  if byte_count <= 0 {
    return 0
  }
  let pages = (byte_count + 65535) / 65536
  let previous_pages = wasm_memory_size()
  if wasm_memory_grow(pages) == -1 {
    return -1
  }
  previous_pages * 65536
}

///|
#cfg(target = "wasm")
#export_name("moonbit_free")
pub fn wasm_free(_ptr : Int32) -> Unit {
  ()
}

///|
#cfg(target = "wasm")
#export_name("moonbit_sparse_spmv_f64")
pub fn wasm_spmv(
  rows : Int32,
  cols : Int32,
  row_ptr : Int32,
  nnz : Int32,
  col_indices : Int32,
  values : Int32,
  x : Int32,
  y_out : Int32,
) -> Int32 {
  if rows <= 0 || rows > MAX_FFI_DIM || cols <= 0 || cols > MAX_FFI_DIM {
    return 1
  }
  if nnz < 0 || nnz > MAX_FFI_NNZ {
    return 1
  }
  let row_ptr_values = wasm_read_i32_array(row_ptr, rows + 1)
  let col_values = wasm_read_i32_array(col_indices, nnz)
  let matrix_values = wasm_read_f64_array(values, nnz)
  let x_values = wasm_read_f64_array(x, cols)
  match ffi_run_spmv(
    rows, cols, nnz, row_ptr_values, col_values, matrix_values, x_values,
  ) {
    Ok(result) => {
      wasm_write_f64_array(y_out, result)
      0
    }
    Err(status) => status
  }
}

///|
#cfg(target = "wasm")
#export_name("moonbit_sparse_pcg_solve_f64")
pub fn wasm_pcg_solve(
  rows : Int32,
  cols : Int32,
  row_ptr : Int32,
  nnz : Int32,
  col_indices : Int32,
  values : Int32,
  b : Int32,
  tol : Double,
  max_iter : Int32,
  x_out : Int32,
) -> Int32 {
  if rows <= 0 || rows > MAX_FFI_DIM || cols <= 0 || cols > MAX_FFI_DIM {
    return 1
  }
  if nnz < 0 || nnz > MAX_FFI_NNZ {
    return 1
  }
  let row_ptr_values = wasm_read_i32_array(row_ptr, rows + 1)
  let col_values = wasm_read_i32_array(col_indices, nnz)
  let matrix_values = wasm_read_f64_array(values, nnz)
  let b_values = wasm_read_f64_array(b, rows)
  match ffi_run_pcg(
    rows,
    cols,
    nnz,
    row_ptr_values,
    col_values,
    matrix_values,
    b_values,
    tol,
    max_iter,
  ) {
    Ok(result) => {
      wasm_write_f64_array(x_out, result)
      0
    }
    Err(status) => status
  }
}
