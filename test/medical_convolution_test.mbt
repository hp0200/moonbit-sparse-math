///|
fn medical_reference_convolution(
  image : Array[Array[Double]],
  kernel : Array[Array[Double]],
) -> Array[Array[Double]] {
  let height = image.length()
  let width = image[0].length()
  let output : Array[Array[Double]] = []
  for y = 0; y < height; y = y + 1 {
    let row = Array::make(width, 0.0)
    for x = 0; x < width; x = x + 1 {
      let mut sum = 0.0
      for ky = 0; ky < 3; ky = ky + 1 {
        for kx = 0; kx < 3; kx = kx + 1 {
          let input_y = y + ky - 1
          let input_x = x + kx - 1
          if input_y >= 0 && input_y < height && input_x >= 0 && input_x < width {
            sum = sum + image[input_y][input_x] * kernel[ky][kx]
          }
        }
      }
      row[x] = sum
    }
    output.push(row)
  }
  output
}

///|
fn medical_assert_close(
  actual : Array[Array[Double]],
  expected : Array[Array[Double]],
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for y = 0; y < actual.length(); y = y + 1 {
    assert_eq(actual[y].length(), expected[y].length())
    for x = 0; x < actual[y].length(); x = x + 1 {
      assert_true((actual[y][x] - expected[y][x]).abs() < 1.0e-9)
    }
  }
}

///|
test "sobel sparse matrices preserve dimensions and bounds" {
  let width = 7
  let height = 5
  let gx = @medical_convolution.make_sobel_matrix(width, height)
  let gy = @medical_convolution.make_sobel_matrix_y(width, height)

  assert_eq(gx.row_ptr.length(), width * height + 1)
  assert_eq(gy.row_ptr.length(), width * height + 1)
  assert_eq(gx.values.length(), gx.col_indices.length())
  assert_eq(gy.values.length(), gy.col_indices.length())
  for col in gx.col_indices {
    assert_true(col >= 0 && col < width * height)
  }
  for col in gy.col_indices {
    assert_true(col >= 0 && col < width * height)
  }
}

///|
test "sobel gx gy and magnitude match direct convolution" {
  let image = [
    [10.0, 10.0, 10.0, 80.0, 80.0],
    [20.0, 20.0, 20.0, 70.0, 70.0],
    [30.0, 30.0, 30.0, 60.0, 60.0],
    [40.0, 40.0, 40.0, 50.0, 50.0],
    [45.0, 45.0, 45.0, 55.0, 55.0],
  ]
  let width = 5
  let height = 5
  let kernel_gx = [[-1.0, 0.0, 1.0], [-2.0, 0.0, 2.0], [-1.0, 0.0, 1.0]]
  let kernel_gy = [[-1.0, -2.0, -1.0], [0.0, 0.0, 0.0], [1.0, 2.0, 1.0]]
  let expected_gx = medical_reference_convolution(image, kernel_gx)
  let expected_gy = medical_reference_convolution(image, kernel_gy)
  let actual_gx = @medical_convolution.apply_convolution(
    image,
    @medical_convolution.make_sobel_matrix(width, height),
  )
  let actual_gy = @medical_convolution.apply_convolution(
    image,
    @medical_convolution.make_sobel_matrix_y(width, height),
  )

  medical_assert_close(actual_gx, expected_gx)
  medical_assert_close(actual_gy, expected_gy)

  let expected_magnitude : Array[Array[Double]] = []
  for y = 0; y < height; y = y + 1 {
    let row = Array::make(width, 0.0)
    for x = 0; x < width; x = x + 1 {
      row[x] = (expected_gx[y][x] * expected_gx[y][x] +
      expected_gy[y][x] * expected_gy[y][x]).sqrt()
    }
    expected_magnitude.push(row)
  }
  medical_assert_close(
    @medical_convolution.apply_sobel_edge(image),
    expected_magnitude,
  )
}

///|
test "medical convolution rejects ragged input" {
  let image = [[1.0, 2.0], [3.0]]
  let matrix = @medical_convolution.make_sobel_matrix(2, 2)

  assert_eq(@medical_convolution.apply_convolution(image, matrix), [])
  assert_eq(@medical_convolution.apply_sobel_edge(image), [])
}

///|
test "medical convolution handles empty images" {
  let empty : Array[Array[Double]] = []
  let matrix = @medical_convolution.make_sobel_matrix(0, 0)

  assert_eq(@medical_convolution.apply_convolution(empty, matrix), [])
  assert_eq(@medical_convolution.apply_sobel_edge(empty), [])
}
