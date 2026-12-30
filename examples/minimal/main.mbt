///|
fn minimal_error_label(error : @root.SparseError) -> String {
  match error {
    @root.SparseError::DimensionMismatch => "DimensionMismatch"
    @root.SparseError::NumericalBreakdown => "NumericalBreakdown"
    @root.SparseError::NotConverged => "NotConverged"
    @root.SparseError::StructuralSingular => "StructuralSingular"
  }
}

///|
fn main {
  let dense : Array[Array[Double]] = [
    [4.0, 1.0, 0.0],
    [1.0, 3.0, 1.0],
    [0.0, 1.0, 2.0],
  ]
  let csr = match @root.from_dense_checked(dense, 0.0) {
    Ok(value) => value
    Err(error) => {
      println(
        "unexpected from_dense_checked error: \{minimal_error_label(error)}",
      )
      return
    }
  }
  let coo = match @root.to_coo_checked(csr) {
    Ok(value) => value
    Err(error) => {
      println("unexpected to_coo_checked error: \{minimal_error_label(error)}")
      return
    }
  }
  let csr_from_coo = match @root.from_coo_checked(coo) {
    Ok(value) => value
    Err(error) => {
      println(
        "unexpected from_coo_checked error: \{minimal_error_label(error)}",
      )
      return
    }
  }
  let direct_coo : @root.CooMatrix[Double] = @root.CooMatrix::{
    rows: 3,
    cols: 3,
    row_indices: [0, 0, 1, 1, 1, 2, 2],
    col_indices: [0, 1, 0, 1, 2, 1, 2],
    values: [4.0, 1.0, 1.0, 3.0, 1.0, 1.0, 2.0],
  }
  let csr_from_direct_coo = match @root.from_coo_checked(direct_coo) {
    Ok(value) => value
    Err(error) => {
      println("unexpected direct COO error: \{minimal_error_label(error)}")
      return
    }
  }

  let x : Array[Double] = [1.0, -1.0, 2.0]
  let y = match @root.spmv(csr_from_coo, x) {
    Ok(value) => value
    Err(error) => {
      println("unexpected spmv error: \{minimal_error_label(error)}")
      return
    }
  }
  let y_direct = match @root.spmv(csr_from_direct_coo, x) {
    Ok(value) => value
    Err(error) => {
      println("unexpected direct COO spmv error: \{minimal_error_label(error)}")
      return
    }
  }
  let solved = match @root.quick_solve(dense, [1.0, 2.0, 3.0]) {
    Ok(value) => value
    Err(error) => {
      println("unexpected quick_solve error: \{minimal_error_label(error)}")
      return
    }
  }

  println("csr nnz = \{csr.values.length()}, coo nnz = \{coo.values.length()}")
  println("spmv = [\{y[0]}, \{y[1]}, \{y[2]}]")
  println("direct COO spmv = [\{y_direct[0]}, \{y_direct[1]}, \{y_direct[2]}]")
  println("quick_solve = [\{solved[0]}, \{solved[1]}, \{solved[2]}]")

  match @root.from_dense_checked([[1.0, 2.0], [3.0]], 0.0) {
    Err(@root.SparseError::DimensionMismatch) =>
      println("expected error: DimensionMismatch")
    Err(error) => println("unexpected error: \{minimal_error_label(error)}")
    Ok(_) => println("unexpected success")
  }
  match @root.spmv(csr_from_coo, [1.0, 2.0]) {
    Err(@root.SparseError::DimensionMismatch) =>
      println("expected error: DimensionMismatch (spmv)")
    Err(error) =>
      println("unexpected spmv error: \{minimal_error_label(error)}")
    Ok(_) => println("unexpected spmv success")
  }
}
