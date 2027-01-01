///|
const REAL_SCHUR_BOUNDARY_NOTE : String = "Real Schur form is computed by Householder Hessenberg reduction and Francis double-shift QR with orthogonal similarity updates; block reordering uses orthogonal Sylvester/QR swaps. Eigenpair residuals are explicit ||A x - lambda x||_2 diagnostics for vectors reconstructed from the Schur form, not guaranteed eigenvalue or eigenvector error bounds. Defective or highly non-normal matrices may not admit a complete eigenbasis; residual and convergence flags are reported honestly instead of claiming accuracy."

///|
const REAL_SCHUR_SINGULAR_TOL : Double = 1.0e-13

///|
/// One eigenvalue (real or complex) extracted from a real Schur form, together
/// with its explicit residual diagnostic.
pub(all) struct SchurEigenvalue {
  value : @algebra.Complex
  residual_norm : Double
  converged : Bool
  is_complex : Bool
}

///|
/// Result of a real Schur decomposition `A = Q T Q^T` with `Q` orthogonal and
/// `T` quasi-upper-triangular (1x1 real blocks and 2x2 conjugate-pair blocks).
///
/// `eigenvalues` follows the diagonal-block order of `quasi_triangular`.
/// `decomposition_residual_norm` is `||A Q - Q T||_F`; per-eigenvalue
/// residual norms are diagnostics only (see `boundary_note`).
pub(all) struct RealSchurResult {
  size : Int32
  tolerance : Double
  quasi_triangular : Array[Array[Double]]
  orthogonal : Array[Array[Double]]
  block_sizes : Array[Int32]
  eigenvalues : Array[SchurEigenvalue]
  real_eigenvalue_count : Int32
  complex_eigenvalue_count : Int32
  decomposition_residual_norm : Double
  residual_summary : EigenResidualSummary
  converged : Bool
  boundary_note : String
}

///|
priv struct SchurBlock {
  start : Int32
  size : Int32
}

///|
fn real_schur_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn real_schur_norm(matrix : Array[Array[Double]]) -> Double {
  let mut scale = 0.0
  for row in matrix {
    for value in row {
      let magnitude = value.abs()
      if magnitude > scale {
        scale = magnitude
      }
    }
  }
  scale
}

///|
fn real_schur_validate_input(
  a : @core.SparseMatrix[Double],
  tol : Double,
) -> Result[Array[Array[Double]], @core.SparseError] {
  if !@core.csr_structure_valid(a) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let n = a.row_ptr.length() - 1
  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !real_schur_is_finite(tol) || tol <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let dense : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    dense.push(Array::make(n, 0.0))
  }
  for row = 0; row < n; row = row + 1 {
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      let col = a.col_indices[position]
      let value = a.values[position]
      if col < 0 || col >= n || !real_schur_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      dense[row][col] = dense[row][col] + value
      if !real_schur_is_finite(dense[row][col]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  Ok(dense)
}

///|
fn real_schur_hessenberg_dense(
  matrix : Array[Array[Double]],
) -> Result[(Array[Array[Double]], Array[Array[Double]]), @core.SparseError] {
  let n = matrix.length()
  let h : Array[Array[Double]] = []
  let q : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    h.push(matrix[row].copy())
    let identity_row = Array::make(n, 0.0)
    identity_row[row] = 1.0
    q.push(identity_row)
  }
  if n <= 2 {
    return Ok((h, q))
  }
  for k = 0; k < n - 2; k = k + 1 {
    let length = n - k - 1
    let v = Array::make(length, 0.0)
    let mut norm_sq = 0.0
    for index = 0; index < length; index = index + 1 {
      let value = h[k + 1 + index][k]
      v[index] = value
      norm_sq = norm_sq + value * value
    }
    if !real_schur_is_finite(norm_sq) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let norm = norm_sq.sqrt()
    if norm <= 1.0e-300 {
      continue
    }
    let alpha = if v[0] >= 0.0 { -norm } else { norm }
    v[0] = v[0] - alpha
    let mut v_norm_sq = 0.0
    for value in v {
      v_norm_sq = v_norm_sq + value * value
    }
    if v_norm_sq <= 1.0e-300 || !real_schur_is_finite(v_norm_sq) {
      continue
    }
    let beta = 2.0 / v_norm_sq
    // Left multiplication: H <- (I - beta v v^T) H.
    for col = 0; col < n; col = col + 1 {
      let mut dot = 0.0
      for index = 0; index < length; index = index + 1 {
        dot = dot + v[index] * h[k + 1 + index][col]
      }
      let factor = beta * dot
      for index = 0; index < length; index = index + 1 {
        h[k + 1 + index][col] = h[k + 1 + index][col] - factor * v[index]
      }
    }
    // Right multiplication: H <- H (I - beta v v^T).
    for row = 0; row < n; row = row + 1 {
      let mut dot = 0.0
      for index = 0; index < length; index = index + 1 {
        dot = dot + h[row][k + 1 + index] * v[index]
      }
      let factor = beta * dot
      for index = 0; index < length; index = index + 1 {
        h[row][k + 1 + index] = h[row][k + 1 + index] - factor * v[index]
      }
    }
    // Accumulate Q <- Q (I - beta v v^T).
    for row = 0; row < n; row = row + 1 {
      let mut dot = 0.0
      for index = 0; index < length; index = index + 1 {
        dot = dot + q[row][k + 1 + index] * v[index]
      }
      let factor = beta * dot
      for index = 0; index < length; index = index + 1 {
        q[row][k + 1 + index] = q[row][k + 1 + index] - factor * v[index]
      }
    }
    for index = 1; index < length; index = index + 1 {
      h[k + 1 + index][k] = 0.0
    }
  }
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < n; col = col + 1 {
      if !real_schur_is_finite(h[row][col]) ||
        !real_schur_is_finite(q[row][col]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  Ok((h, q))
}

///|
fn real_schur_better_sign(value : Double, reference : Double) -> Double {
  if reference >= 0.0 {
    value
  } else {
    -value
  }
}

///|
/// Francis double-shift QR iteration on an upper Hessenberg matrix with
/// accumulated orthogonal transformations `Q`. This is the hqr2-style
/// reduction to real quasi-upper-triangular Schur form: 1x1 blocks for real
/// eigenvalues and 2x2 blocks for complex conjugate pairs.
fn real_schur_qr_hessenberg(
  h : Array[Array[Double]],
  q : Array[Array[Double]],
) -> Result[Unit, @core.SparseError] {
  let n = h.length()
  if n == 0 {
    return Ok(())
  }
  let mut norm = 0.0
  for row = 0; row < n; row = row + 1 {
    let start = if row > 0 { row - 1 } else { 0 }
    for col = start; col < n; col = col + 1 {
      norm = norm + h[row][col].abs()
    }
  }
  if !real_schur_is_finite(norm) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if norm == 0.0 {
    return Ok(())
  }
  let eps = 2.220446049250313e-16
  let mut exshift = 0.0
  let low = 0
  let mut high = n - 1
  let mut iter = 0
  while high >= low {
    let mut l = high
    while l > low {
      let mut scale = h[l - 1][l - 1].abs() + h[l][l].abs()
      if scale == 0.0 {
        scale = norm
      }
      if h[l][l - 1].abs() < eps * scale {
        h[l][l - 1] = 0.0
        break
      }
      l = l - 1
    }
    if l == high {
      h[high][high] = h[high][high] + exshift
      high = high - 1
      iter = 0
    } else if l == high - 1 {
      let w = h[high][high - 1] * h[high - 1][high]
      let p = (h[high - 1][high - 1] - h[high][high]) * 0.5
      let qq = p * p + w
      let mut z = qq.abs().sqrt()
      h[high][high] = h[high][high] + exshift
      h[high - 1][high - 1] = h[high - 1][high - 1] + exshift
      let x = h[high][high]
      if qq >= 0.0 {
        z = p + real_schur_better_sign(z, p)
        // p is reused below as a rotation component; qq/w only served the root.
        if w != 0.0 && z != 0.0 {
          let unused_root = x - w / z
          ignore(unused_root)
        }
        let lower = h[high][high - 1]
        let scale = lower.abs() + z.abs()
        if scale > 0.0 {
          let mut p_rot = lower / scale
          let mut q_rot = z / scale
          let r = (p_rot * p_rot + q_rot * q_rot).sqrt()
          if !real_schur_is_finite(r) || r == 0.0 {
            return Err(@core.SparseError::NumericalBreakdown)
          }
          p_rot = p_rot / r
          q_rot = q_rot / r
          for col = high - 1; col < n; col = col + 1 {
            let temp = h[high - 1][col]
            h[high - 1][col] = q_rot * temp + p_rot * h[high][col]
            h[high][col] = q_rot * h[high][col] - p_rot * temp
          }
          for row = 0; row <= high; row = row + 1 {
            let temp = h[row][high - 1]
            h[row][high - 1] = q_rot * temp + p_rot * h[row][high]
            h[row][high] = q_rot * h[row][high] - p_rot * temp
          }
          for row = 0; row < n; row = row + 1 {
            let temp = q[row][high - 1]
            q[row][high - 1] = q_rot * temp + p_rot * q[row][high]
            q[row][high] = q_rot * q[row][high] - p_rot * temp
          }
          h[high][high - 1] = 0.0
        }
      }
      high = high - 2
      iter = 0
    } else {
      let mut x = h[high][high]
      let mut y = h[high - 1][high - 1]
      let mut w = h[high][high - 1] * h[high - 1][high]
      if iter == 10 {
        exshift = exshift + x
        for index = low; index <= high; index = index + 1 {
          h[index][index] = h[index][index] - x
        }
        let s = h[high][high - 1].abs() + h[high - 1][high - 2].abs()
        x = 0.75 * s
        y = 0.75 * s
        w = -0.4375 * s * s
      }
      if iter == 30 {
        let mut s = (y - x) * 0.5
        s = s * s + w
        if s > 0.0 {
          s = s.sqrt()
          if y < x {
            s = -s
          }
          s = x - w / ((y - x) * 0.5 + s)
          for index = low; index <= high; index = index + 1 {
            h[index][index] = h[index][index] - s
          }
          exshift = exshift + s
          x = 0.964
          y = 0.964
          w = 0.964
        }
      }
      iter = iter + 1
      if iter > 300 {
        return Err(@core.SparseError::NotConverged)
      }
      let mut m = high - 2
      let mut p = 0.0
      let mut qq = 0.0
      let mut r = 0.0
      while m >= l {
        let z = h[m][m]
        r = x - z
        let s = y - z
        let denominator = h[m + 1][m]
        if denominator == 0.0 || !real_schur_is_finite(denominator) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        p = (r * s - w) / denominator + h[m][m + 1]
        qq = h[m + 1][m + 1] - z - r - s
        r = h[m + 2][m + 1]
        let scale = p.abs() + qq.abs() + r.abs()
        if scale != 0.0 {
          p = p / scale
          qq = qq / scale
          r = r / scale
        }
        if m == l {
          break
        }
        if h[m][m - 1].abs() * (qq.abs() + r.abs()) <
          eps *
          (p.abs() * (h[m - 1][m - 1].abs() + z.abs() + h[m + 1][m + 1].abs())) {
          break
        }
        m = m - 1
      }
      for index = m + 2; index <= high; index = index + 1 {
        h[index][index - 2] = 0.0
        if index > m + 2 {
          h[index][index - 3] = 0.0
        }
      }
      for k = m; k <= high - 1; k = k + 1 {
        let notlast = k != high - 1
        let mut p_step = p
        let mut q_step = qq
        let mut r_step = r
        let mut xscale = 1.0
        if k != m {
          p_step = h[k][k - 1]
          q_step = h[k + 1][k - 1]
          r_step = if notlast { h[k + 2][k - 1] } else { 0.0 }
          xscale = p_step.abs() + q_step.abs() + r_step.abs()
          if xscale == 0.0 {
            continue
          }
          p_step = p_step / xscale
          q_step = q_step / xscale
          r_step = r_step / xscale
        }
        let norm_step = (p_step * p_step + q_step * q_step + r_step * r_step).sqrt()
        if !real_schur_is_finite(norm_step) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        let signed_s = if p_step < 0.0 { -norm_step } else { norm_step }
        if signed_s != 0.0 {
          if k != m {
            h[k][k - 1] = -signed_s * xscale
          } else if l != m {
            h[k][k - 1] = -h[k][k - 1]
          }
          p_step = p_step + signed_s
          let vx = p_step / signed_s
          let vy = q_step / signed_s
          let vz = r_step / signed_s
          let vq = q_step / p_step
          let vr = r_step / p_step
          // Row modifications.
          for col = k; col < n; col = col + 1 {
            let mut p_row = h[k][col] + vq * h[k + 1][col]
            if notlast {
              p_row = p_row + vr * h[k + 2][col]
              h[k + 2][col] = h[k + 2][col] - p_row * vz
            }
            h[k][col] = h[k][col] - p_row * vx
            h[k + 1][col] = h[k + 1][col] - p_row * vy
          }
          // Column modifications.
          let row_limit = if high < k + 3 { high } else { k + 3 }
          for row = 0; row <= row_limit; row = row + 1 {
            let mut p_col = vx * h[row][k] + vy * h[row][k + 1]
            if notlast {
              p_col = p_col + vz * h[row][k + 2]
              h[row][k + 2] = h[row][k + 2] - p_col * vr
            }
            h[row][k] = h[row][k] - p_col
            h[row][k + 1] = h[row][k + 1] - p_col * vq
          }
          // Accumulate orthogonal transformations Q <- Q U.
          for row = 0; row < n; row = row + 1 {
            let mut p_acc = vx * q[row][k] + vy * q[row][k + 1]
            if notlast {
              p_acc = p_acc + vz * q[row][k + 2]
              q[row][k + 2] = q[row][k + 2] - p_acc * vr
            }
            q[row][k] = q[row][k] - p_acc
            q[row][k + 1] = q[row][k + 1] - p_acc * vq
          }
        }
      }
    }
  }
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < n; col = col + 1 {
      if !real_schur_is_finite(h[row][col]) ||
        !real_schur_is_finite(q[row][col]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  Ok(())
}

///|
fn real_schur_parse_blocks(t : Array[Array[Double]]) -> Array[SchurBlock] {
  let n = t.length()
  let scale = if real_schur_norm(t) > 1.0 { real_schur_norm(t) } else { 1.0 }
  let threshold = scale * 1.0e-14
  let blocks : Array[SchurBlock] = []
  let mut index = 0
  while index < n {
    if index + 1 < n && t[index + 1][index].abs() > threshold {
      blocks.push(SchurBlock::{ start: index, size: 2, })
      index = index + 2
    } else {
      blocks.push(SchurBlock::{ start: index, size: 1, })
      index = index + 1
    }
  }
  blocks
}

///|
fn real_schur_blocks_to_sizes(blocks : Array[SchurBlock]) -> Array[Int32] {
  let sizes : Array[Int32] = []
  for block in blocks {
    sizes.push(block.size)
  }
  sizes
}

///|
fn real_schur_block_values(
  t : Array[Array[Double]],
  block : SchurBlock,
) -> Array[@algebra.Complex] {
  if block.size == 1 {
    return [@algebra.Complex::new(t[block.start][block.start], 0.0)]
  }
  let a = t[block.start][block.start]
  let b = t[block.start][block.start + 1]
  let c = t[block.start + 1][block.start]
  let d = t[block.start + 1][block.start + 1]
  let mean = 0.5 * (a + d)
  let half_difference = 0.5 * (a - d)
  let discriminant = half_difference * half_difference + b * c
  if discriminant >= 0.0 {
    let root = discriminant.sqrt()
    return [
      @algebra.Complex::new(mean + root, 0.0),
      @algebra.Complex::new(mean - root, 0.0),
    ]
  }
  let imaginary = (-discriminant).sqrt()
  [
    @algebra.Complex::new(mean, imaginary),
    @algebra.Complex::new(mean, -imaginary),
  ]
}

///|
fn real_schur_eigenvector_for_block(
  t : Array[Array[Double]],
  blocks : Array[SchurBlock],
  target_block : Int32,
  lambda : @algebra.Complex,
  singular_scale : Double,
) -> (Array[@algebra.Complex], Bool) {
  let n = t.length()
  let y = Array::make(n, @algebra.Complex::new(0.0, 0.0))
  let mut incomplete = false
  let target = blocks[target_block]
  let start = target.start
  if target.size == 1 {
    y[start] = @algebra.Complex::new(1.0, 0.0)
  } else {
    let a = t[start][start]
    let b = t[start][start + 1]
    let c = t[start + 1][start]
    let d = t[start + 1][start + 1]
    let c1_first = @algebra.Complex::new(b, 0.0)
    let c1_second = eigen_complex_sub(lambda, @algebra.Complex::new(a, 0.0))
    let c2_first = eigen_complex_sub(lambda, @algebra.Complex::new(d, 0.0))
    let c2_second = @algebra.Complex::new(c, 0.0)
    let norm1 = eigen_complex_modulus(c1_first) +
      eigen_complex_modulus(c1_second)
    let norm2 = eigen_complex_modulus(c2_first) +
      eigen_complex_modulus(c2_second)
    if norm1 >= norm2 && norm1 > 1.0e-300 {
      y[start] = c1_first
      y[start + 1] = c1_second
    } else if norm2 > 1.0e-300 {
      y[start] = c2_first
      y[start + 1] = c2_second
    } else {
      y[start] = @algebra.Complex::new(1.0, 0.0)
      incomplete = true
    }
  }
  let mut block_index = target_block - 1
  while block_index >= 0 {
    let block = blocks[block_index]
    let row_start = block.start
    let row_end = row_start + block.size
    let rhs = Array::make(block.size, @algebra.Complex::new(0.0, 0.0))
    for local_row = 0; local_row < block.size; local_row = local_row + 1 {
      let mut sum = @algebra.Complex::new(0.0, 0.0)
      for col = row_end; col < n; col = col + 1 {
        let entry = @algebra.Complex::new(t[row_start + local_row][col], 0.0)
        sum = eigen_complex_add(sum, eigen_complex_mul(entry, y[col]))
      }
      rhs[local_row] = eigen_complex_neg(sum)
    }
    if block.size == 1 {
      let diagonal = eigen_complex_sub(
        @algebra.Complex::new(t[row_start][row_start], 0.0),
        lambda,
      )
      if !eigen_complex_is_finite(diagonal) ||
        eigen_complex_modulus(diagonal) <= singular_scale {
        incomplete = true
        y[row_start] = @algebra.Complex::new(0.0, 0.0)
      } else {
        y[row_start] = eigen_complex_div(rhs[0], diagonal)
        if !eigen_complex_is_finite(y[row_start]) {
          incomplete = true
          y[row_start] = @algebra.Complex::new(0.0, 0.0)
        }
      }
    } else {
      let m00 = eigen_complex_sub(
        @algebra.Complex::new(t[row_start][row_start], 0.0),
        lambda,
      )
      let m01 = @algebra.Complex::new(t[row_start][row_start + 1], 0.0)
      let m10 = @algebra.Complex::new(t[row_start + 1][row_start], 0.0)
      let m11 = eigen_complex_sub(
        @algebra.Complex::new(t[row_start + 1][row_start + 1], 0.0),
        lambda,
      )
      let determinant = eigen_complex_sub(
        eigen_complex_mul(m00, m11),
        eigen_complex_mul(m01, m10),
      )
      if !eigen_complex_is_finite(determinant) ||
        eigen_complex_modulus(determinant) <= singular_scale {
        incomplete = true
        y[row_start] = @algebra.Complex::new(0.0, 0.0)
        y[row_start + 1] = @algebra.Complex::new(0.0, 0.0)
      } else {
        let first = eigen_complex_div(
          eigen_complex_sub(
            eigen_complex_mul(rhs[0], m11),
            eigen_complex_mul(m01, rhs[1]),
          ),
          determinant,
        )
        let second = eigen_complex_div(
          eigen_complex_sub(
            eigen_complex_mul(m00, rhs[1]),
            eigen_complex_mul(m10, rhs[0]),
          ),
          determinant,
        )
        if !eigen_complex_is_finite(first) || !eigen_complex_is_finite(second) {
          incomplete = true
          y[row_start] = @algebra.Complex::new(0.0, 0.0)
          y[row_start + 1] = @algebra.Complex::new(0.0, 0.0)
        } else {
          y[row_start] = first
          y[row_start + 1] = second
        }
      }
    }
    block_index = block_index - 1
  }
  if !eigen_complex_normalize_in_place(y) {
    incomplete = true
    for index = 0; index < n; index = index + 1 {
      y[index] = @algebra.Complex::new(0.0, 0.0)
    }
    y[start] = @algebra.Complex::new(1.0, 0.0)
  }
  (y, !incomplete)
}

///|
fn real_schur_eigenpair_residual(
  a : @core.SparseMatrix[Double],
  t : Array[Array[Double]],
  q : Array[Array[Double]],
  blocks : Array[SchurBlock],
  block_index : Int32,
  lambda : @algebra.Complex,
  matrix_scale : Double,
  tol : Double,
) -> Result[(Double, Bool), @core.SparseError] {
  let n = t.length()
  let singular_scale = if matrix_scale > 1.0 {
    matrix_scale * REAL_SCHUR_SINGULAR_TOL
  } else {
    REAL_SCHUR_SINGULAR_TOL
  }
  let (y, complete) = real_schur_eigenvector_for_block(
    t, blocks, block_index, lambda, singular_scale,
  )
  let real_vector = Array::make(n, 0.0)
  let imag_vector = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let mut real_sum = 0.0
    let mut imag_sum = 0.0
    for col = 0; col < n; col = col + 1 {
      real_sum = real_sum + q[row][col] * y[col].real
      imag_sum = imag_sum + q[row][col] * y[col].imag
    }
    real_vector[row] = real_sum
    imag_vector[row] = imag_sum
  }
  let mut norm_sq = 0.0
  for index = 0; index < n; index = index + 1 {
    norm_sq = norm_sq +
      real_vector[index] * real_vector[index] +
      imag_vector[index] * imag_vector[index]
  }
  if !real_schur_is_finite(norm_sq) || norm_sq <= 1.0e-30 {
    return Ok((1.0, false))
  }
  let norm = norm_sq.sqrt()
  for index = 0; index < n; index = index + 1 {
    real_vector[index] = real_vector[index] / norm
    imag_vector[index] = imag_vector[index] / norm
  }
  let ax_real = match @core.spmv(a, real_vector) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let ax_imag = match @core.spmv(a, imag_vector) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut squared = 0.0
  for index = 0; index < n; index = index + 1 {
    let lambda_real_part = lambda.real * real_vector[index] -
      lambda.imag * imag_vector[index]
    let lambda_imag_part = lambda.real * imag_vector[index] +
      lambda.imag * real_vector[index]
    let diff_real = ax_real[index] - lambda_real_part
    let diff_imag = ax_imag[index] - lambda_imag_part
    squared = squared + diff_real * diff_real + diff_imag * diff_imag
  }
  if !real_schur_is_finite(squared) || squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let residual_norm = squared.sqrt()
  let mut residual_scale = 1.0
  if matrix_scale > residual_scale {
    residual_scale = matrix_scale
  }
  let abs_lambda = eigen_complex_modulus(lambda)
  if abs_lambda > residual_scale {
    residual_scale = abs_lambda
  }
  let converged = complete && residual_norm <= tol * residual_scale
  Ok((residual_norm, converged))
}

///|
fn real_schur_decomposition_residual_norm(
  a : @core.SparseMatrix[Double],
  t : Array[Array[Double]],
  q : Array[Array[Double]],
) -> Result[Double, @core.SparseError] {
  let n = t.length()
  let mut squared = 0.0
  for col = 0; col < n; col = col + 1 {
    let q_column = Array::make(n, 0.0)
    for row = 0; row < n; row = row + 1 {
      q_column[row] = q[row][col]
    }
    let aq = match @core.spmv(a, q_column) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    for row = 0; row < n; row = row + 1 {
      let mut qt = 0.0
      for index = 0; index < n; index = index + 1 {
        qt = qt + q[row][index] * t[index][col]
      }
      let difference = aq[row] - qt
      squared = squared + difference * difference
    }
  }
  if !real_schur_is_finite(squared) || squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(squared.sqrt())
}

///|
fn real_schur_build_result(
  a : @core.SparseMatrix[Double],
  t : Array[Array[Double]],
  q : Array[Array[Double]],
  tol : Double,
) -> Result[RealSchurResult, @core.SparseError] {
  let n = t.length()
  let matrix_scale = eigen_operator_max_abs(a)
  let blocks = real_schur_parse_blocks(t)
  let block_sizes = real_schur_blocks_to_sizes(blocks)
  let eigenvalues : Array[SchurEigenvalue] = []
  let residuals : Array[Double] = []
  let converged_flags : Array[Bool] = []
  let mut real_count = 0
  let mut complex_count = 0
  for block_index = 0
      block_index < blocks.length()
      block_index = block_index + 1 {
    let values = real_schur_block_values(t, blocks[block_index])
    for value in values {
      let (residual_norm, converged) = match
        real_schur_eigenpair_residual(
          a, t, q, blocks, block_index, value, matrix_scale, tol,
        ) {
        Ok(result) => result
        Err(error) => return Err(error)
      }
      let is_complex = value.imag.abs() >
        1.0e-15 * (1.0 + eigen_complex_modulus(value))
      if is_complex {
        complex_count = complex_count + 1
      } else {
        real_count = real_count + 1
      }
      eigenvalues.push(SchurEigenvalue::{
        value,
        residual_norm,
        converged,
        is_complex,
      })
      residuals.push(residual_norm)
      converged_flags.push(converged)
    }
  }
  let decomposition_residual = match
    real_schur_decomposition_residual_norm(a, t, q) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let summary = eigen_residual_summary_from_samples(residuals, converged_flags)
  let residual_scale = if matrix_scale > 1.0 { matrix_scale } else { 1.0 }
  let decomposition_ok = decomposition_residual <=
    tol * residual_scale * (1.0 + n.to_double())
  let converged = if n == 0 {
    true
  } else {
    summary.available && summary.all_converged && decomposition_ok
  }
  Ok(RealSchurResult::{
    size: n,
    tolerance: tol,
    quasi_triangular: t,
    orthogonal: q,
    block_sizes,
    eigenvalues,
    real_eigenvalue_count: real_count,
    complex_eigenvalue_count: complex_count,
    decomposition_residual_norm: decomposition_residual,
    residual_summary: summary,
    converged,
    boundary_note: REAL_SCHUR_BOUNDARY_NOTE,
  })
}

///|
/// Computes the real Schur decomposition `A = Q T Q^T` of a square finite CSR
/// matrix using Householder Hessenberg reduction followed by Francis
/// double-shift QR iteration (hqr2-style).
///
/// `Q` is orthogonal and `T` is real quasi-upper-triangular with 1x1 blocks
/// for real eigenvalues and 2x2 blocks for complex conjugate pairs. The result
/// also reports real/complex eigenvalues, explicit per-eigenvalue residuals
/// `||A x - lambda x||_2`, the decomposition residual `||A Q - Q T||_F`, an
/// `EigenResidualSummary`, and a boundary note stating the non-symmetric /
/// defective accuracy limitations. Malformed or non-square input returns
/// `DimensionMismatch`; non-finite values or invalid tolerance return
/// `NumericalBreakdown`.
pub fn real_schur_decomposition(
  a : @core.SparseMatrix[Double],
  tol : Double,
) -> Result[RealSchurResult, @core.SparseError] {
  let dense = match real_schur_validate_input(a, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let n = dense.length()
  if n == 0 {
    return real_schur_build_result(a, [], [], tol)
  }
  let (h, q) = match real_schur_hessenberg_dense(dense) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match real_schur_qr_hessenberg(h, q) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  real_schur_build_result(a, h, q, tol)
}

///|
fn real_schur_solve_linear(
  matrix : Array[Array[Double]],
  rhs : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let size = matrix.length()
  if size == 0 {
    return Ok([])
  }
  let work : Array[Array[Double]] = []
  let mut scale = 0.0
  for row = 0; row < size; row = row + 1 {
    work.push(matrix[row].copy())
    for value in matrix[row] {
      let magnitude = value.abs()
      if magnitude > scale {
        scale = magnitude
      }
    }
  }
  let rhs_work = rhs.copy()
  let pivot_floor = if scale > 1.0 { scale * 1.0e-12 } else { 1.0e-12 }
  for col = 0; col < size; col = col + 1 {
    let mut pivot_row = col
    let mut pivot_magnitude = work[col][col].abs()
    for row = col + 1; row < size; row = row + 1 {
      let magnitude = work[row][col].abs()
      if magnitude > pivot_magnitude {
        pivot_magnitude = magnitude
        pivot_row = row
      }
    }
    if !real_schur_is_finite(pivot_magnitude) || pivot_magnitude <= pivot_floor {
      return Err(@core.SparseError::NotConverged)
    }
    if pivot_row != col {
      let saved_row = work[col]
      work[col] = work[pivot_row]
      work[pivot_row] = saved_row
      let saved_rhs = rhs_work[col]
      rhs_work[col] = rhs_work[pivot_row]
      rhs_work[pivot_row] = saved_rhs
    }
    let pivot = work[col][col]
    for row = col + 1; row < size; row = row + 1 {
      let factor = work[row][col] / pivot
      if !real_schur_is_finite(factor) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      work[row][col] = 0.0
      for target = col + 1; target < size; target = target + 1 {
        work[row][target] = work[row][target] - factor * work[col][target]
      }
      rhs_work[row] = rhs_work[row] - factor * rhs_work[col]
    }
  }
  let solution = Array::make(size, 0.0)
  let mut row = size - 1
  while row >= 0 {
    let mut sum = rhs_work[row]
    for col = row + 1; col < size; col = col + 1 {
      sum = sum - work[row][col] * solution[col]
    }
    let diagonal = work[row][row]
    if !real_schur_is_finite(diagonal) || diagonal.abs() <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    solution[row] = sum / diagonal
    if !real_schur_is_finite(solution[row]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    row = row - 1
  }
  Ok(solution)
}

///|
/// Orthogonal similarity swap of two adjacent Schur blocks of sizes `p` and
/// `q_size` starting at `start` in `T` (and updating `Q`).
///
/// For the block upper-triangular form `[[A, B], [0, D]]`, the Sylvester
/// equation `A X - X D = -B` defines the invariant subspace graph `[X; I]`.
/// Orthonormalizing its columns and completing to an orthogonal basis gives
/// a local orthogonal `U` such that `U^T T U` has the `D` block first.
fn real_schur_swap_blocks(
  t : Array[Array[Double]],
  q : Array[Array[Double]],
  start : Int32,
  p_size : Int32,
  q_size : Int32,
) -> Result[Unit, @core.SparseError] {
  let total = p_size + q_size
  let n = t.length()
  let system_size = p_size * q_size
  let system : Array[Array[Double]] = []
  for _row = 0; _row < system_size; _row = _row + 1 {
    system.push(Array::make(system_size, 0.0))
  }
  let rhs = Array::make(system_size, 0.0)
  for i = 0; i < p_size; i = i + 1 {
    for j = 0; j < q_size; j = j + 1 {
      let equation = i * q_size + j
      for k = 0; k < p_size; k = k + 1 {
        let column = k * q_size + j
        system[equation][column] = system[equation][column] +
          t[start + i][start + k]
      }
      for k = 0; k < q_size; k = k + 1 {
        let column = i * q_size + k
        system[equation][column] = system[equation][column] -
          t[start + p_size + k][start + p_size + j]
      }
      rhs[equation] = -t[start + i][start + p_size + j]
    }
  }
  let solution = match real_schur_solve_linear(system, rhs) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let columns : Array[Array[Double]] = []
  for j = 0; j < q_size; j = j + 1 {
    let vector = Array::make(total, 0.0)
    for i = 0; i < p_size; i = i + 1 {
      vector[i] = solution[i * q_size + j]
    }
    vector[p_size + j] = 1.0
    let norm = eigen_orthogonalize(vector, columns)
    if !real_schur_is_finite(norm) || norm <= 1.0e-12 {
      return Err(@core.SparseError::NotConverged)
    }
    for index = 0; index < total; index = index + 1 {
      vector[index] = vector[index] / norm
    }
    columns.push(vector)
  }
  for basis_index = 0; basis_index < total; basis_index = basis_index + 1 {
    if columns.length() >= total {
      break
    }
    let vector = Array::make(total, 0.0)
    vector[basis_index] = 1.0
    let norm = eigen_orthogonalize(vector, columns)
    if !real_schur_is_finite(norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if norm > 1.0e-10 {
      for index = 0; index < total; index = index + 1 {
        vector[index] = vector[index] / norm
      }
      columns.push(vector)
    }
  }
  if columns.length() != total {
    return Err(@core.SparseError::NotConverged)
  }
  let u_matrix : Array[Array[Double]] = []
  for row = 0; row < total; row = row + 1 {
    let u_row = Array::make(total, 0.0)
    for col = 0; col < total; col = col + 1 {
      u_row[col] = columns[col][row]
    }
    u_matrix.push(u_row)
  }
  // Right multiplication: T[:, start:start+total] <- T[:, start:start+total] U.
  let temp : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    let temp_row = Array::make(total, 0.0)
    for col = 0; col < total; col = col + 1 {
      let mut sum = 0.0
      for index = 0; index < total; index = index + 1 {
        sum = sum + t[row][start + index] * u_matrix[index][col]
      }
      temp_row[col] = sum
    }
    temp.push(temp_row)
  }
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < total; col = col + 1 {
      t[row][start + col] = temp[row][col]
    }
  }
  // Left multiplication: local rows <- U^T * local rows of updated T.
  let new_rows : Array[Array[Double]] = []
  for local_row = 0; local_row < total; local_row = local_row + 1 {
    let new_row = Array::make(n, 0.0)
    for col = 0; col < n; col = col + 1 {
      let mut sum = 0.0
      for index = 0; index < total; index = index + 1 {
        sum = sum + u_matrix[index][local_row] * t[start + index][col]
      }
      new_row[col] = sum
    }
    new_rows.push(new_row)
  }
  for local_row = 0; local_row < total; local_row = local_row + 1 {
    for col = 0; col < n; col = col + 1 {
      t[start + local_row][col] = new_rows[local_row][col]
    }
  }
  // Accumulate Q <- Q U on the affected columns.
  let q_temp : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    let temp_row = Array::make(total, 0.0)
    for col = 0; col < total; col = col + 1 {
      let mut sum = 0.0
      for index = 0; index < total; index = index + 1 {
        sum = sum + q[row][start + index] * u_matrix[index][col]
      }
      temp_row[col] = sum
    }
    q_temp.push(temp_row)
  }
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < total; col = col + 1 {
      q[row][start + col] = q_temp[row][col]
    }
  }
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < total; col = col + 1 {
      if !real_schur_is_finite(t[row][start + col]) ||
        !real_schur_is_finite(q[row][start + col]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  Ok(())
}

///|
fn real_schur_clean_quasi_triangular(
  t : Array[Array[Double]],
  block_sizes : Array[Int32],
) -> Unit {
  let n = t.length()
  let allowed_subdiagonal = Array::make(n, false)
  let mut start = 0
  for size in block_sizes {
    if size == 2 && start + 1 < n {
      allowed_subdiagonal[start + 1] = true
    }
    start = start + size
  }
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < row; col = col + 1 {
      if col == row - 1 && allowed_subdiagonal[row] {
        continue
      }
      t[row][col] = 0.0
    }
  }
}

///|
/// Reorders a real Schur form so that the `count` eigenvalues best matching
/// `target` occupy the leading Schur blocks.
///
/// Blocks are swapped by orthogonal adjacent-block transformations (Sylvester
/// equation plus QR/Gram-Schmidt completion), updating the quasi-triangular
/// matrix and orthogonal factor while preserving the decomposition of `a`.
/// Complex conjugate pairs are kept together, so when `count` falls inside a
/// 2x2 conjugate block that block is moved as a whole and the leading block
/// eigenvalue count may exceed `count` by one. The input `schur` must have
/// been produced for the same matrix `a`; dimensions and finite entries are
/// checked, and an unsolvable Sylvester swap (for example repeated
/// eigenvalues with coupled blocks) returns `Err(NotConverged)`. Residuals
/// and the convergence summary are recomputed after reordering.
pub fn real_schur_reorder(
  a : @core.SparseMatrix[Double],
  schur : RealSchurResult,
  target : EigenvalueTarget,
  count : Int32,
) -> Result[RealSchurResult, @core.SparseError] {
  let dense = match real_schur_validate_input(a, schur.tolerance) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let n = dense.length()
  if schur.size != n ||
    schur.quasi_triangular.length() != n ||
    schur.orthogonal.length() != n ||
    count < 0 ||
    count > n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let t : Array[Array[Double]] = []
  let q : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    if schur.quasi_triangular[row].length() != n ||
      schur.orthogonal[row].length() != n {
      return Err(@core.SparseError::DimensionMismatch)
    }
    let t_row = schur.quasi_triangular[row].copy()
    let q_row = schur.orthogonal[row].copy()
    for value in t_row {
      if !real_schur_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    for value in q_row {
      if !real_schur_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    t.push(t_row)
    q.push(q_row)
  }
  if count == 0 {
    return real_schur_build_result(a, t, q, schur.tolerance)
  }
  let blocks = real_schur_parse_blocks(t)
  let block_count = blocks.length()
  let scores : Array[@algebra.Complex] = []
  for block in blocks {
    let values = real_schur_block_values(t, block)
    let mut best = values[0]
    for index = 1; index < values.length(); index = index + 1 {
      if eigen_ritz_value_better(values[index], best, target) {
        best = values[index]
      }
    }
    scores.push(best)
  }
  let desired : Array[Int32] = Array::make(block_count, 0)
  for index = 0; index < block_count; index = index + 1 {
    desired[index] = index
  }
  desired.sort_by((left, right) => {
    if eigen_ritz_value_better(scores[left], scores[right], target) {
      -1
    } else if eigen_ritz_value_better(scores[right], scores[left], target) {
      1
    } else {
      left.compare(right)
    }
  })
  let current_ids : Array[Int32] = Array::make(block_count, 0)
  let current_sizes : Array[Int32] = Array::make(block_count, 1)
  for index = 0; index < block_count; index = index + 1 {
    current_ids[index] = index
    current_sizes[index] = blocks[index].size
  }
  for position = 0; position < block_count; position = position + 1 {
    let wanted = desired[position]
    let mut current = position
    while current < block_count && current_ids[current] != wanted {
      current = current + 1
    }
    if current >= block_count {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    while current > position {
      let mut left_start = 0
      for index = 0; index < current - 1; index = index + 1 {
        left_start = left_start + current_sizes[index]
      }
      let left_size = current_sizes[current - 1]
      let right_size = current_sizes[current]
      match real_schur_swap_blocks(t, q, left_start, left_size, right_size) {
        Ok(_) => ()
        Err(error) => return Err(error)
      }
      let saved_size = current_sizes[current - 1]
      current_sizes[current - 1] = current_sizes[current]
      current_sizes[current] = saved_size
      let saved_id = current_ids[current - 1]
      current_ids[current - 1] = current_ids[current]
      current_ids[current] = saved_id
      current = current - 1
    }
  }
  real_schur_clean_quasi_triangular(t, current_sizes)
  real_schur_build_result(a, t, q, schur.tolerance)
}
