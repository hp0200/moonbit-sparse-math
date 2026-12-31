///|

///|
fn medical_empty_csr() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], cols: 0, }
}

///|
fn medical_kernel_entries() -> Array[(Int32, Int32, Double)] {
  [
    (-1, -1, -1.0),
    (-1, 0, 0.0),
    (-1, 1, 1.0),
    (0, -1, -2.0),
    (0, 0, 0.0),
    (0, 1, 2.0),
    (1, -1, -1.0),
    (1, 0, 0.0),
    (1, 1, 1.0),
  ]
}

///|
fn medical_kernel_entries_y() -> Array[(Int32, Int32, Double)] {
  [
    (-1, -1, -1.0),
    (-1, 0, -2.0),
    (-1, 1, -1.0),
    (0, -1, 0.0),
    (0, 0, 0.0),
    (0, 1, 0.0),
    (1, -1, 1.0),
    (1, 0, 2.0),
    (1, 1, 1.0),
  ]
}

///|
fn make_convolution_matrix(
  width : Int32,
  height : Int32,
  kernel : Array[(Int32, Int32, Double)],
) -> @core.SparseMatrix[Double] {
  if width <= 0 || height <= 0 {
    return medical_empty_csr()
  }

  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for y = 0; y < height; y = y + 1 {
    for x = 0; x < width; x = x + 1 {
      for entry in kernel {
        let (dy, dx, coefficient) = entry
        let input_y = y + dy
        let input_x = x + dx
        if coefficient != 0.0 &&
          input_y >= 0 &&
          input_y < height &&
          input_x >= 0 &&
          input_x < width {
          values.push(coefficient)
          col_indices.push(input_y * width + input_x)
        }
      }
      row_ptr.push(values.length())
    }
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols: height * width, }
}

///|
/// Builds the horizontal Sobel gradient matrix for a row-major image.
///
/// The matrix has `width * height` rows and columns. Out-of-bounds neighbours
/// are omitted, which is equivalent to a zero-padded border.
pub fn make_sobel_matrix(
  width : Int32,
  height : Int32,
) -> @core.SparseMatrix[Double] {
  make_convolution_matrix(width, height, medical_kernel_entries())
}

///|
/// Builds the vertical Sobel gradient matrix for a row-major image.
pub fn make_sobel_matrix_y(
  width : Int32,
  height : Int32,
) -> @core.SparseMatrix[Double] {
  make_convolution_matrix(width, height, medical_kernel_entries_y())
}

///|
fn flatten_image(
  dense_image : Array[Array[Double]],
) -> Result[(Array[Double], Int32, Int32), @core.SparseError] {
  let height = dense_image.length()
  if height == 0 {
    return Ok(([], 0, 0))
  }
  let width = dense_image[0].length()
  if width == 0 {
    return Ok(([], 0, 0))
  }
  for row in dense_image {
    if row.length() != width {
      return Err(@core.DimensionMismatch)
    }
  }

  let image : Array[Double] = []
  for row in dense_image {
    for value in row {
      image.push(value)
    }
  }
  Ok((image, width, height))
}

///|
/// Applies a sparse convolution matrix to a dense grayscale image.
///
/// The image is flattened in row-major order, multiplied with SpMV, and folded
/// back to the original image shape. Malformed images or dimension mismatches
/// return an empty array.
pub fn apply_convolution(
  dense_image : Array[Array[Double]],
  kernel_matrix : @core.SparseMatrix[Double],
) -> Array[Array[Double]] {
  let (image, width, height) = match flatten_image(dense_image) {
    Ok(value) => value
    Err(_) => return []
  }
  if width == 0 || height == 0 {
    return []
  }
  let flat = match @core.spmv(kernel_matrix, image) {
    Ok(value) => value
    Err(_) => return []
  }
  if flat.length() != width * height {
    return []
  }

  let output : Array[Array[Double]] = []
  for y = 0; y < height; y = y + 1 {
    let row = Array::make(width, 0.0)
    for x = 0; x < width; x = x + 1 {
      row[x] = flat[y * width + x]
    }
    output.push(row)
  }
  output
}

///|
/// Computes the raw Sobel gradient magnitude for a flattened image vector.
pub fn sobel_edge_flat(
  image : Array[Double],
  width : Int32,
  height : Int32,
) -> Array[Double] {
  if width <= 0 || height <= 0 || image.length() != width * height {
    return []
  }
  let gx_matrix = make_sobel_matrix(width, height)
  let gy_matrix = make_sobel_matrix_y(width, height)
  sobel_edge_with_matrices(image, width, height, gx_matrix, gy_matrix)
}

///|
/// Computes Sobel gradient magnitude with caller-provided gradient matrices.
///
/// Reusing prepared matrices avoids rebuilding the sparse operator on every
/// frame, which matters for interactive and Wasm workloads.
pub fn sobel_edge_with_matrices(
  image : Array[Double],
  width : Int32,
  height : Int32,
  gx_matrix : @core.SparseMatrix[Double],
  gy_matrix : @core.SparseMatrix[Double],
) -> Array[Double] {
  if width <= 0 || height <= 0 || image.length() != width * height {
    return []
  }
  let gx = match @core.spmv(gx_matrix, image) {
    Ok(value) => value
    Err(_) => return []
  }
  let gy = match @core.spmv(gy_matrix, image) {
    Ok(value) => value
    Err(_) => return []
  }
  if gx.length() != image.length() || gy.length() != image.length() {
    return []
  }

  let edges : Array[Double] = []
  for i = 0; i < image.length(); i = i + 1 {
    edges.push((gx[i] * gx[i] + gy[i] * gy[i]).sqrt())
  }
  edges
}

///|
/// Computes the raw Sobel gradient magnitude while preserving image shape.
pub fn apply_sobel_edge(
  dense_image : Array[Array[Double]],
) -> Array[Array[Double]] {
  let (image, width, height) = match flatten_image(dense_image) {
    Ok(value) => value
    Err(_) => return []
  }
  if width == 0 || height == 0 {
    return []
  }
  let edges = sobel_edge_flat(image, width, height)
  if edges.length() != width * height {
    return []
  }

  let output : Array[Array[Double]] = []
  for y = 0; y < height; y = y + 1 {
    let row = Array::make(width, 0.0)
    for x = 0; x < width; x = x + 1 {
      row[x] = edges[y * width + x]
    }
    output.push(row)
  }
  output
}
