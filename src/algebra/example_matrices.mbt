///|
/// One small reusable example matrix with a stable name and usage purpose.
///
/// The `purpose` string describes which library features and tests the matrix
/// is intended to exercise (for example Cholesky/LDLT, GMRES, JSON I/O, or
/// graph statistics).
pub(all) struct ExampleMatrix {
  name : String
  purpose : String
  matrix : @core.SparseMatrix[Double]
}

///|
/// Returns the small 3x3 symmetric positive-definite example matrix
/// `[[4, 1, 0], [1, 3, 1], [0, 1, 2]]`.
///
/// It is strictly diagonally dominant, so it suits `numeric_cholesky`,
/// `cholesky_solve`, PCG, three-valued SPD diagnostics, and health reports.
pub fn example_spd_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]], 0.0)
}

///|
/// Returns the small 3x3 symmetric indefinite example matrix
/// `[[2, 1, 0], [1, -1, 1], [0, 1, 2]]`.
///
/// It is symmetric with a negative diagonal entry, so Cholesky rejects it
/// while `ldlt_factor` / `ldlt_solve` and GMRES can handle it; the SPD
/// diagnostic reports `NotPositiveDefinite`.
pub fn example_symmetric_indefinite_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[2.0, 1.0, 0.0], [1.0, -1.0, 1.0], [0.0, 1.0, 2.0]], 0.0)
}

///|
/// Returns the small 3x3 non-symmetric example matrix
/// `[[4, 1, 2], [0, 3, 1], [1, 0, 2]]`.
///
/// It is a complete non-symmetric pattern for GMRES, Arnoldi eigenvalue
/// estimation, general SpMV/transpose products, and JSON/CSV round trips.
pub fn example_nonsymmetric_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[4.0, 1.0, 2.0], [0.0, 3.0, 1.0], [1.0, 0.0, 2.0]], 0.0)
}

///|
/// Returns the small 3x3 singular example matrix `diag(1, 1, 0)`.
///
/// Its structural rank is 2, so structural-rank and structural-singularity
/// gates reject it before numerical solves; it also demonstrates conservative
/// positive-definiteness classification and health risk reporting.
pub fn example_singular_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 0.0]], 0.0)
}

///|
/// Returns the small 2x4 rectangular example matrix
/// `[[1, 0, 2, 0], [0, 3, 0, 0]]`.
///
/// Its explicit logical column count is 4, including the trailing empty
/// column, so it exercises rectangular CSR conversions, SELL/CSV/JSON I/O,
/// slicing, and dimension validation.
pub fn example_rectangular_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[1.0, 0.0, 2.0, 0.0], [0.0, 3.0, 0.0, 0.0]], 0.0)
}

///|
/// Returns a small 4x4 symmetric graph-adjacency matrix with a self-loop at
/// node 0, an edge path 0-1-2, and an isolated node 3.
///
/// It is intended for `graph_structure_stats`, RCM/minimum-degree ordering,
/// fill-in analysis, adjacency-list conversion, and graph-related tests.
pub fn example_graph_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense(
    [
      [1.0, 1.0, 0.0, 0.0],
      [1.0, 0.0, 1.0, 0.0],
      [0.0, 1.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.0],
    ],
    0.0,
  )
}

///|
/// Returns the catalog of all six reusable example matrices with stable names
/// and purpose descriptions.
///
/// Entries are ordered as SPD, symmetric indefinite, non-symmetric, singular,
/// rectangular, and graph examples. Every matrix is constructed in MoonBit
/// from `from_dense` and is small enough to be reused directly in tests and
/// documentation examples.
pub fn example_matrix_catalog() -> Array[ExampleMatrix] {
  [
    ExampleMatrix::{
      name: "spd_3x3",
      purpose: "SPD 3x3: Cholesky/PCG, SPD diagnostics, health report, JSON/CSV export",
      matrix: example_spd_matrix(),
    },
    ExampleMatrix::{
      name: "symmetric_indefinite_3x3",
      purpose: "Symmetric indefinite 3x3: LDLT/GMRES, non-SPD diagnostics, Cholesky rejection",
      matrix: example_symmetric_indefinite_matrix(),
    },
    ExampleMatrix::{
      name: "nonsymmetric_3x3",
      purpose: "Non-symmetric 3x3: GMRES, Arnoldi, transpose operators, general I/O",
      matrix: example_nonsymmetric_matrix(),
    },
    ExampleMatrix::{
      name: "singular_3x3",
      purpose: "Singular 3x3 diag(1,1,0): structural rank/singularity gates and health risk",
      matrix: example_singular_matrix(),
    },
    ExampleMatrix::{
      name: "rectangular_2x4",
      purpose: "Rectangular 2x4 with explicit trailing empty column: conversions, I/O, slicing",
      matrix: example_rectangular_matrix(),
    },
    ExampleMatrix::{
      name: "graph_4x4",
      purpose: "Graph 4x4 with self-loop and isolated node: graph stats, ordering, fill analysis",
      matrix: example_graph_matrix(),
    },
  ]
}
