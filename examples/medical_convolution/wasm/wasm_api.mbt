///|
const MED_WIDTH : Int32 = 0

///|
const MED_HEIGHT : Int32 = 1

///|
const MED_COUNT : Int32 = 2

///|
const MED_INPUT_PTR : Int32 = 3

///|
const MED_OUTPUT_PTR : Int32 = 4

///|
const MED_NNZ : Int32 = 5

///|
const MED_READY : Int32 = 6

///|
const MED_BUFFER_BASE : Int32 = 7

///|
const MED_BUFFER_CAPACITY : Int32 = 8

///|
const MED_MAX_DIMENSION : Int32 = 512

///|
let medical_state : Array[Int32] = [0, 0, 0, 0, 0, 0, 0, 0, 0]

///|
let medical_matrices : Array[@core.SparseMatrix[Double]] = [
  @core.SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], cols: 0, },
  @core.SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], cols: 0, },
]

///|
extern "wasm" fn store_f64(address : Int32, value : Double) =
  #|(func (param i32 f64) (f64.store (local.get 0) (local.get 1)))

///|
extern "wasm" fn load_f64(address : Int32) -> Double =
  #|(func (param i32) (result f64) (f64.load (local.get 0)))

///|
extern "wasm" fn allocate_linear_bytes(byte_count : Int32) -> Int32 =
  #|(func (param i32) (result i32)
  #|  (local $pages i32)
  #|  (local $old_pages i32)
  #|  (local.set $pages
  #|    (i32.div_u
  #|      (i32.add (local.get 0) (i32.const 65535))
  #|      (i32.const 65536)))
  #|  (local.set $old_pages (memory.size))
  #|  (if (i32.eq (memory.grow (local.get $pages)) (i32.const -1))
  #|    (then (return (i32.const -1))))
  #|  (i32.shl (local.get $old_pages) (i32.const 16)))

///|
/// Builds the Sobel CSR matrices and allocates the input/output image buffers.
///
/// The returned address points to `width * height` contiguous `f64` values.
/// JavaScript writes grayscale pixels there before calling `medical_run`.
#export_name("medical_prepare")
pub fn medical_prepare(width : Int32, height : Int32) -> Int32 {
  medical_state[MED_READY] = 0
  if width < 3 ||
    height < 3 ||
    width > MED_MAX_DIMENSION ||
    height > MED_MAX_DIMENSION {
    return -1
  }
  let count = width * height
  let gx = @convolution.make_sobel_matrix(width, height)
  let gy = @convolution.make_sobel_matrix_y(width, height)
  medical_matrices[0] = gx
  medical_matrices[1] = gy

  let base = if medical_state[MED_BUFFER_CAPACITY] >= count {
    medical_state[MED_BUFFER_BASE]
  } else {
    let address = allocate_linear_bytes(count * 16)
    if address < 0 {
      return -1
    }
    medical_state[MED_BUFFER_BASE] = address
    medical_state[MED_BUFFER_CAPACITY] = count
    address
  }

  medical_state[MED_WIDTH] = width
  medical_state[MED_HEIGHT] = height
  medical_state[MED_COUNT] = count
  medical_state[MED_INPUT_PTR] = base
  medical_state[MED_OUTPUT_PTR] = base + count * 8
  medical_state[MED_NNZ] = gx.values.length()
  medical_state[MED_READY] = 1
  base
}

///|
/// Runs Sobel edge detection over the prepared input buffer.
///
/// Returns `1` on success and `0` on invalid state or numerical failure.
#export_name("medical_run")
pub fn medical_run() -> Int32 {
  if medical_state[MED_READY] != 1 {
    return 0
  }
  let count = medical_state[MED_COUNT]
  let width = medical_state[MED_WIDTH]
  let height = medical_state[MED_HEIGHT]
  let image : Array[Double] = Array::make(count, 0.0)
  for i = 0; i < count; i = i + 1 {
    image[i] = load_f64(medical_state[MED_INPUT_PTR] + i * 8)
  }
  let edges = @convolution.sobel_edge_with_matrices(
    image,
    width,
    height,
    medical_matrices[0],
    medical_matrices[1],
  )
  if edges.length() != count {
    return 0
  }

  let mut maximum = 0.0
  for value in edges {
    if value > maximum {
      maximum = value
    }
  }
  let scale = if maximum > 0.0 { 255.0 / maximum } else { 1.0 }
  let output = medical_state[MED_OUTPUT_PTR]
  for i = 0; i < count; i = i + 1 {
    store_f64(output + i * 8, edges[i] * scale)
  }
  1
}

///|
#export_name("medical_input_ptr")
pub fn medical_input_ptr() -> Int32 {
  medical_state[MED_INPUT_PTR]
}

///|
#export_name("medical_output_ptr")
pub fn medical_output_ptr() -> Int32 {
  medical_state[MED_OUTPUT_PTR]
}

///|
#export_name("medical_width")
pub fn medical_width() -> Int32 {
  medical_state[MED_WIDTH]
}

///|
#export_name("medical_height")
pub fn medical_height() -> Int32 {
  medical_state[MED_HEIGHT]
}

///|
#export_name("medical_image_count")
pub fn medical_image_count() -> Int32 {
  medical_state[MED_COUNT]
}

///|
#export_name("medical_matrix_nnz")
pub fn medical_matrix_nnz() -> Int32 {
  medical_state[MED_NNZ]
}

///|
#export_name("medical_ready")
pub fn medical_ready() -> Int32 {
  medical_state[MED_READY]
}
