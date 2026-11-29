#!/usr/bin/env python3
"""Generate an independent SciPy SpMV oracle for a Matrix Market file."""

from __future__ import annotations

import argparse
import inspect
import json
from pathlib import Path

import numpy as np
from scipy import sparse
from scipy.io import mmread


REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MATRIX = REPO_ROOT / "test_data" / "bcsstk01.mtx"
DEFAULT_OUTPUT = REPO_ROOT / "test_data" / "oracle.json"
VECTOR_FORMULA = "x[i] = (i % 5) - 2"


def default_vector(size: int) -> np.ndarray:
    """Return a deterministic, exactly representable right-hand side."""
    indices = np.arange(size, dtype=np.int64)
    return ((indices % 5) - 2).astype(np.float64)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("matrix", nargs="?", type=Path, default=DEFAULT_MATRIX)
    parser.add_argument("-o", "--output", type=Path, default=DEFAULT_OUTPUT)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    matrix_path = args.matrix.resolve()
    output_path = args.output.resolve()

    mmread_options = {}
    if "spmatrix" in inspect.signature(mmread).parameters:
        mmread_options["spmatrix"] = True
    matrix = mmread(matrix_path, **mmread_options)
    if sparse.issparse(matrix):
        csr = matrix.tocsr().astype(np.float64)
    else:
        csr = sparse.csr_matrix(np.asarray(matrix, dtype=np.float64))

    vector = default_vector(csr.shape[1])
    result = np.asarray(csr @ vector, dtype=np.float64)
    if not np.all(np.isfinite(result)):
        raise ValueError("SpMV result contains a non-finite value")

    payload = {
        "matrix": matrix_path.name,
        "generator": "scipy.sparse",
        "vector_formula": VECTOR_FORMULA,
        "vector": vector.tolist(),
        "result": result.tolist(),
    }
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("w", encoding="utf-8", newline="\n") as handle:
        json.dump(payload, handle, indent=2, allow_nan=False)
        handle.write("\n")

    print(f"wrote {output_path} ({csr.shape[0]}x{csr.shape[1]}, {csr.nnz} nnz)")


if __name__ == "__main__":
    main()
