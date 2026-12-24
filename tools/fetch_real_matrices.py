#!/usr/bin/env python3
"""Download real SuiteSparse matrices and verify SHA256 checksums.

SuiteSparse Matrix Collection distributes each matrix as a ``.tar.gz`` archive
that contains ``<name>/<name>.mtx``. This script downloads the official archive,
extracts only the expected Matrix Market file without trusting archive paths,
and keeps the extracted ``.mtx`` files under ``test_data/real/`` (git-ignored).

The manifest at ``test_data/manifest_real.json`` stores the expected SHA256 of
both the archive and the extracted ``.mtx`` file. Missing checksums are filled
in automatically after a successful download/verification; pinned checksums are
always verified and a mismatch is a hard error.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
import tarfile
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path, PurePosixPath
from typing import Any


REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = REPO_ROOT / "test_data" / "manifest_real.json"
DEFAULT_OUTPUT_DIR = REPO_ROOT / "test_data" / "real"
USER_AGENT = "Mozilla/5.0 (compatible; moonbit-sparse-math-bench/1.0)"
CHUNK_SIZE = 1 << 20
REQUIRED_CATEGORIES = (
    "spd",
    "symmetric_indefinite",
    "nonsymmetric",
    "rectangular",
)
ALLOWED_APPLICABLE_SOLVERS = {"pcg", "gmres"}
HEX_DIGITS = set("0123456789abcdef")


class FetchError(RuntimeError):
    """Raised when a matrix cannot be downloaded or validated."""


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--manifest",
        type=Path,
        default=DEFAULT_MANIFEST,
        help=f"manifest JSON path (default: {DEFAULT_MANIFEST})",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=DEFAULT_OUTPUT_DIR,
        help=f"directory for extracted .mtx files (default: {DEFAULT_OUTPUT_DIR})",
    )
    parser.add_argument(
        "--only",
        help="comma-separated matrix ids to fetch (default: all manifest entries)",
    )
    parser.add_argument(
        "--list",
        action="store_true",
        help="list manifest entries and exit",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="verify cached files against manifest without downloading",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="re-download archives even when a verified local .mtx exists",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=120.0,
        help="per-request timeout in seconds (default: 120)",
    )
    parser.add_argument(
        "--retries",
        type=int,
        default=3,
        help="download attempts per archive (default: 3)",
    )
    return parser.parse_args()


def load_manifest(path: Path) -> dict[str, Any]:
    try:
        with path.open("r", encoding="utf-8") as handle:
            manifest = json.load(handle)
    except OSError as exc:
        raise FetchError(f"cannot read manifest {path}: {exc}") from exc
    except json.JSONDecodeError as exc:
        raise FetchError(f"invalid manifest JSON {path}: {exc}") from exc

    entries = manifest.get("matrices")
    if not isinstance(entries, list) or not entries:
        raise FetchError("manifest must contain a non-empty 'matrices' array")
    seen: set[str] = set()
    for index, entry in enumerate(entries):
        if not isinstance(entry, dict):
            raise FetchError(f"manifest matrices[{index}] must be an object")
        for field in ("id", "group", "name", "category", "local_file"):
            value = entry.get(field)
            if not isinstance(value, str) or not value:
                raise FetchError(
                    f"manifest matrices[{index}] is missing string field '{field}'"
                )
        if entry["id"] in seen:
            raise FetchError(f"duplicate matrix id in manifest: {entry['id']}")
        seen.add(entry["id"])
        if entry["category"] not in REQUIRED_CATEGORIES:
            raise FetchError(
                f"manifest {entry['id']}: unsupported category {entry['category']!r}"
            )
        solvers = entry.get("applicable_solvers")
        if not isinstance(solvers, list) or not all(
            isinstance(item, str) for item in solvers
        ):
            raise FetchError(
                f"manifest {entry['id']}: missing string array 'applicable_solvers'"
            )
        unknown_solvers = [
            item for item in solvers if item not in ALLOWED_APPLICABLE_SOLVERS
        ]
        if unknown_solvers:
            raise FetchError(
                f"manifest {entry['id']}: unsupported applicable solver(s): "
                f"{', '.join(unknown_solvers)}"
            )
        if len(set(solvers)) != len(solvers):
            raise FetchError(
                f"manifest {entry['id']}: duplicate entries in 'applicable_solvers'"
            )
    return manifest


def validate_manifest_schema(manifest: dict[str, Any]) -> None:
    """Validate category coverage, metadata, and solver-scope annotations."""

    entries = manifest["matrices"]
    counts = {category: 0 for category in REQUIRED_CATEGORIES}
    for entry in entries:
        matrix_id = entry["id"]
        for field in ("rows", "cols", "stored_nnz", "expanded_nnz"):
            value = entry.get(field)
            if not isinstance(value, int) or isinstance(value, bool) or value <= 0:
                raise FetchError(
                    f"manifest {matrix_id}: missing or invalid positive integer '{field}'"
                )
        for field in ("symmetric", "positive_definite"):
            if not isinstance(entry.get(field), bool):
                raise FetchError(
                    f"manifest {matrix_id}: missing boolean '{field}'"
                )
        category = entry["category"]
        counts[category] += 1
        solvers = entry["applicable_solvers"]
        if category == "spd":
            if not (entry["symmetric"] and entry["positive_definite"]):
                raise FetchError(
                    f"manifest {matrix_id}: spd entries must be symmetric and positive definite"
                )
            if "pcg" not in solvers:
                raise FetchError(
                    f"manifest {matrix_id}: spd entries must include 'pcg' in applicable_solvers"
                )
        elif category == "symmetric_indefinite":
            if not entry["symmetric"] or entry["positive_definite"]:
                raise FetchError(
                    f"manifest {matrix_id}: symmetric_indefinite entries must be symmetric and not positive definite"
                )
            if "pcg" in solvers:
                raise FetchError(
                    f"manifest {matrix_id}: PCG is not applicable to symmetric_indefinite entries"
                )
        elif category == "nonsymmetric":
            if entry["symmetric"]:
                raise FetchError(
                    f"manifest {matrix_id}: nonsymmetric entries must have symmetric=false"
                )
            if "pcg" in solvers:
                raise FetchError(
                    f"manifest {matrix_id}: PCG is not applicable to nonsymmetric entries"
                )
        elif category == "rectangular":
            if entry["symmetric"]:
                raise FetchError(
                    f"manifest {matrix_id}: rectangular entries must have symmetric=false"
                )
            if entry["rows"] == entry["cols"]:
                raise FetchError(
                    f"manifest {matrix_id}: rectangular entries must have rows != cols"
                )
            if solvers:
                raise FetchError(
                    f"manifest {matrix_id}: PCG/GMRES are not applicable to rectangular entries"
                )
        for field in ("sha256_archive", "sha256_mtx"):
            digest = entry.get(field)
            if (
                not isinstance(digest, str)
                or len(digest) != 64
                or any(ch not in HEX_DIGITS for ch in digest.lower())
            ):
                raise FetchError(
                    f"manifest {matrix_id}: missing or invalid 64-hex '{field}'"
                )
        if not str(entry["local_file"]).startswith("test_data/real/"):
            raise FetchError(
                f"manifest {matrix_id}: downloaded cache must live under test_data/real/"
            )
    for category in REQUIRED_CATEGORIES:
        if counts[category] < 2:
            raise FetchError(
                f"manifest must cover at least 2 '{category}' matrices, found {counts[category]}"
            )


def save_manifest(path: Path, manifest: dict[str, Any]) -> None:
    tmp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            "w",
            encoding="utf-8",
            newline="\n",
            dir=path.parent,
            prefix=path.name + ".",
            suffix=".tmp",
            delete=False,
        ) as handle:
            tmp_path = Path(handle.name)
            json.dump(manifest, handle, indent=2, ensure_ascii=False, allow_nan=False)
            handle.write("\n")
        os.replace(tmp_path, path)
    except OSError as exc:
        if tmp_path is not None and tmp_path.exists():
            tmp_path.unlink(missing_ok=True)
        raise FetchError(f"cannot write manifest {path}: {exc}") from exc


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while True:
            chunk = handle.read(CHUNK_SIZE)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def download_file(url: str, destination: Path, timeout: float, retries: int) -> None:
    last_error: Exception | None = None
    attempts = max(1, retries)
    for attempt in range(1, attempts + 1):
        request = urllib.request.Request(
            url,
            headers={
                "User-Agent": USER_AGENT,
                "Accept": "application/gzip, application/octet-stream, */*",
            },
        )
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                with destination.open("wb") as output:
                    while True:
                        chunk = response.read(CHUNK_SIZE)
                        if not chunk:
                            break
                        output.write(chunk)
            return
        except (
            urllib.error.HTTPError,
            urllib.error.URLError,
            TimeoutError,
            ConnectionError,
            OSError,
        ) as exc:
            last_error = exc
            destination.unlink(missing_ok=True)
            if attempt >= attempts:
                break
            delay = min(2 ** attempt, 15)
            print(
                f"  download attempt {attempt}/{attempts} failed ({exc}); "
                f"retrying in {delay}s",
                file=sys.stderr,
            )
            time.sleep(delay)
    raise FetchError(f"failed to download {url}: {last_error}")


def find_mtx_member(archive: tarfile.TarFile, matrix_name: str) -> tarfile.TarInfo:
    expected = f"{matrix_name}.mtx"
    matches: list[tarfile.TarInfo] = []
    for member in archive.getmembers():
        normalized = PurePosixPath(member.name)
        if normalized.is_absolute() or ".." in normalized.parts:
            continue
        if not member.isfile():
            continue
        if normalized.name == expected:
            matches.append(member)
    if len(matches) != 1:
        names = ", ".join(m.name for m in archive.getmembers()[:10])
        raise FetchError(
            f"expected exactly one {matrix_name}.mtx in archive, found "
            f"{len(matches)} (sample members: {names})"
        )
    return matches[0]


def extract_archive_mtx(
    archive_path: Path,
    matrix_name: str,
    destination: Path,
) -> None:
    with tarfile.open(archive_path, mode="r:gz") as archive:
        member = find_mtx_member(archive, matrix_name)
        extracted = archive.extractfile(member)
        if extracted is None:
            raise FetchError(f"archive member {member.name} is not readable")
        with extracted, destination.open("wb") as output:
            while True:
                chunk = extracted.read(CHUNK_SIZE)
                if not chunk:
                    break
                output.write(chunk)


def inspect_mtx(path: Path) -> dict[str, Any]:
    """Read Matrix Market metadata and expanded NNZ for symmetric inputs."""

    header_seen = False
    dimensions: tuple[int, int, int] | None = None
    symmetric = False
    off_diagonal = 0

    with path.open("rb") as handle:
        for raw_line in handle:
            line = raw_line.strip()
            if not line:
                continue
            if not header_seen:
                tokens = line.decode("ascii", errors="strict").lower().split()
                if (
                    len(tokens) != 5
                    or tokens[:4] != ["%%matrixmarket", "matrix", "coordinate", "real"]
                    or tokens[4] not in {"general", "symmetric"}
                ):
                    raise FetchError(
                        "unsupported Matrix Market header; read_mtx requires "
                        "'coordinate real general' or 'coordinate real symmetric'"
                    )
                symmetric = tokens[4] == "symmetric"
                header_seen = True
                continue
            if line.startswith(b"%"):
                continue
            if dimensions is None:
                parts = line.split()
                if len(parts) != 3:
                    raise FetchError("invalid Matrix Market size line")
                rows, cols, stored_nnz = (int(part) for part in parts)
                dimensions = (rows, cols, stored_nnz)
                if not symmetric:
                    break
                continue
            if symmetric:
                parts = line.split()
                if len(parts) < 3:
                    raise FetchError("invalid Matrix Market entry line")
                if int(parts[0]) != int(parts[1]):
                    off_diagonal += 1

    if not header_seen:
        raise FetchError("empty Matrix Market file or missing header")
    if dimensions is None:
        raise FetchError("missing Matrix Market size line")
    rows, cols, stored_nnz = dimensions
    expanded_nnz = stored_nnz + off_diagonal if symmetric else stored_nnz
    return {
        "rows": rows,
        "cols": cols,
        "stored_nnz": stored_nnz,
        "expanded_nnz": expanded_nnz,
        "symmetric": symmetric,
    }


def update_or_verify(
    entry: dict[str, Any],
    field: str,
    actual: Any,
    allow_fill: bool,
    label: str,
) -> bool:
    expected = entry.get(field)
    if expected is None:
        if allow_fill:
            entry[field] = actual
            return True
        return False
    if expected != actual:
        raise FetchError(
            f"{label}: manifest {field}={expected!r} does not match actual {actual!r}"
        )
    return False


def mtx_output_path(output_dir: Path, entry: dict[str, Any]) -> Path:
    return output_dir / f"{entry['id']}.mtx"


def verify_metadata(
    entry: dict[str, Any],
    metadata: dict[str, Any],
    *,
    allow_fill: bool,
) -> bool:
    changed = False
    for field in ("rows", "cols", "stored_nnz", "expanded_nnz", "symmetric"):
        changed |= update_or_verify(
            entry, field, metadata[field], allow_fill, entry["id"]
        )
    return changed


def fetch_entry(
    entry: dict[str, Any],
    output_dir: Path,
    *,
    force: bool,
    check_only: bool,
    timeout: float,
    retries: int,
) -> bool:
    """Fetch or verify one matrix. Returns True when manifest changed."""

    matrix_id = entry["id"]
    group = entry["group"]
    name = entry["name"]
    output_path = mtx_output_path(output_dir, entry)
    output_dir.mkdir(parents=True, exist_ok=True)
    changed = False
    expected_archive_sha = entry.get("sha256_archive")
    expected_mtx_sha = entry.get("sha256_mtx")

    if output_path.exists() and not force:
        actual_mtx_sha = sha256_file(output_path)
        if expected_mtx_sha is None:
            metadata = inspect_mtx(output_path)
            changed |= verify_metadata(entry, metadata, allow_fill=True)
            changed |= update_or_verify(
                entry,
                "sha256_mtx",
                actual_mtx_sha,
                True,
                matrix_id,
            )
            changed |= update_or_verify(
                entry,
                "mtx_bytes",
                output_path.stat().st_size,
                True,
                matrix_id,
            )
            print(
                f"{matrix_id}: verified cached {output_path} "
                f"({metadata['rows']}x{metadata['cols']}, "
                f"{metadata['expanded_nnz']} nnz)"
            )
        elif actual_mtx_sha == expected_mtx_sha:
            metadata = inspect_mtx(output_path)
            changed |= verify_metadata(entry, metadata, allow_fill=False)
            print(
                f"{matrix_id}: cache hit {output_path} "
                f"({metadata['rows']}x{metadata['cols']}, "
                f"{metadata['expanded_nnz']} nnz)"
            )
        else:
            raise FetchError(
                f"{matrix_id}: cached file SHA256 {actual_mtx_sha} does not match "
                f"manifest {expected_mtx_sha}; rerun with --force to re-download"
            )
        return changed

    if check_only:
        raise FetchError(f"{matrix_id}: missing cached matrix {output_path}")

    archive_url = entry.get("download_url") or (
        f"https://sparse.tamu.edu/MM/{group}/{name}.tar.gz"
    )
    print(f"{matrix_id}: downloading {archive_url}")

    with tempfile.TemporaryDirectory(prefix=f"moonbit-{matrix_id}-") as tmp_dir:
        tmp_root = Path(tmp_dir)
        archive_path = tmp_root / f"{name}.tar.gz"
        tmp_mtx_path = tmp_root / f"{name}.mtx"

        download_file(archive_url, archive_path, timeout=timeout, retries=retries)
        archive_sha = sha256_file(archive_path)
        archive_bytes = archive_path.stat().st_size
        if expected_archive_sha is not None and archive_sha != expected_archive_sha:
            raise FetchError(
                f"{matrix_id}: archive SHA256 {archive_sha} does not match manifest "
                f"{expected_archive_sha}"
            )

        extract_archive_mtx(archive_path, name, tmp_mtx_path)
        metadata = inspect_mtx(tmp_mtx_path)
        mtx_sha = sha256_file(tmp_mtx_path)
        mtx_bytes = tmp_mtx_path.stat().st_size
        if expected_mtx_sha is not None and mtx_sha != expected_mtx_sha:
            raise FetchError(
                f"{matrix_id}: extracted .mtx SHA256 {mtx_sha} does not match "
                f"manifest {expected_mtx_sha}"
            )
        changed |= verify_metadata(entry, metadata, allow_fill=True)
        changed |= update_or_verify(
            entry, "sha256_archive", archive_sha, True, matrix_id
        )
        changed |= update_or_verify(entry, "sha256_mtx", mtx_sha, True, matrix_id)
        changed |= update_or_verify(
            entry, "archive_bytes", archive_bytes, True, matrix_id
        )
        changed |= update_or_verify(entry, "mtx_bytes", mtx_bytes, True, matrix_id)

        output_path.parent.mkdir(parents=True, exist_ok=True)
        fd, temp_name = tempfile.mkstemp(
            prefix=output_path.name + ".",
            suffix=".tmp",
            dir=output_path.parent,
        )
        os.close(fd)
        staged = Path(temp_name)
        try:
            with tmp_mtx_path.open("rb") as source, staged.open("wb") as target:
                shutil.copyfileobj(source, target, CHUNK_SIZE)
            os.replace(staged, output_path)
        finally:
            staged.unlink(missing_ok=True)

    print(
        f"{matrix_id}: saved {output_path} "
        f"({metadata['rows']}x{metadata['cols']}, {metadata['expanded_nnz']} nnz, "
        f"sha256={mtx_sha[:12]}...)"
    )
    return changed


def main() -> int:
    args = parse_args()
    manifest_path = args.manifest.resolve()
    output_dir = args.output_dir.resolve()
    try:
        manifest = load_manifest(manifest_path)
        entries: list[dict[str, Any]] = manifest["matrices"]

        if args.list:
            validate_manifest_schema(manifest)
            for entry in entries:
                solvers = ",".join(entry["applicable_solvers"]) or "none"
                print(
                    f"{entry['id']}: {entry['category']} "
                    f"symmetric={entry['symmetric']} solvers={solvers} "
                    f"({entry['group']}/{entry['name']}) -> {entry['local_file']}"
                )
            return 0
        if args.check:
            validate_manifest_schema(manifest)

        selected = entries
        if args.only:
            wanted = [item.strip() for item in args.only.split(",") if item.strip()]
            known = {entry["id"] for entry in entries}
            unknown = [item for item in wanted if item not in known]
            if unknown:
                raise FetchError(f"unknown matrix id(s) in --only: {', '.join(unknown)}")
            wanted_set = set(wanted)
            selected = [entry for entry in entries if entry["id"] in wanted_set]

        changed = False
        failed: list[str] = []
        for entry in selected:
            try:
                changed |= fetch_entry(
                    entry,
                    output_dir,
                    force=args.force,
                    check_only=args.check,
                    timeout=args.timeout,
                    retries=args.retries,
                )
            except FetchError as exc:
                failed.append(str(exc))
                print(f"error: {exc}", file=sys.stderr)

        if changed:
            save_manifest(manifest_path, manifest)
            print(f"updated manifest: {manifest_path}")

        if failed:
            print(f"{len(failed)} matrix operation(s) failed", file=sys.stderr)
            return 1
        return 0
    except FetchError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
