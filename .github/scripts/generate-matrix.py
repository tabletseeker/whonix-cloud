#!/usr/bin/env python3

## Copyright (C) 2026-2027 tabletseeker <tabletseeker-git@protonmail.com>
## See the LICENSE for conditions of reproduction or redistribution.
## All rights reserved by the repository maintainer

import json
import os
import re
import sys
from pathlib import Path

ID_PATTERN = re.compile(r"^[a-z0-9][a-z0-9-]*$")

REQUIRED_NON_EMPTY_FIELDS = (
    "release_flavor",
    "flavors_list",
    "arch",
    "target",
    "type",
    "container_engine",
)

REQUIRED_STRING_FIELDS = (
    "flavor_meta_packages_to_install",
    "install_package_list",
    "derivative_apt_repository_opts",
)


class MatrixError(Exception):
    """Raised when matrix asset definitions or selection tokens are invalid."""


def fail(message: str) -> None:
    print(f"ERROR: {message}", file=sys.stderr)
    raise SystemExit(1)


def log(message: str) -> None:
    print(f"INFO: {message}", file=sys.stderr)


def validate_single_or_bundle(doc: dict, path: Path) -> None:
    for field in REQUIRED_NON_EMPTY_FIELDS:
        val = doc.get(field)
        if not isinstance(val, str) or not val.strip():
            raise MatrixError(f"Asset '{path}' missing non-empty string field '{field}'.")

    for field in REQUIRED_STRING_FIELDS:
        val = doc.get(field)
        if not isinstance(val, str):
            raise MatrixError(f"Asset '{path}' must define string field '{field}'.")


def validate_group(doc: dict, path: Path) -> None:
    members = doc.get("assets")
    if not isinstance(members, list) or not members:
        raise MatrixError(f"Group '{path}' must define a non-empty list in 'assets'.")

    seen_members: set[str] = set()
    for member in members:
        if not isinstance(member, str) or not ID_PATTERN.match(member):
            raise MatrixError(f"Group '{path}' contains invalid member ID '{member}'.")
        if member in seen_members:
            raise MatrixError(f"Group '{path}' contains duplicate member ID '{member}'.")
        seen_members.add(member)


def load_asset_index(asset_dir: Path) -> dict[str, dict]:
    if not asset_dir.is_dir():
        raise MatrixError(f"Matrix asset directory not found: {asset_dir}")

    json_files = sorted(asset_dir.rglob("*.json"))
    if not json_files:
        raise MatrixError(f"No matrix JSON files found under {asset_dir}")

    index: dict[str, dict] = {}
    sources: dict[str, Path] = {}

    for path in json_files:
        try:
            doc = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            raise MatrixError(f"Malformed JSON in '{path}': {exc}") from exc

        if not isinstance(doc, dict):
            raise MatrixError(f"Root element in '{path}' must be a JSON object.")

        asset_id = doc.get("id")
        if not isinstance(asset_id, str) or not ID_PATTERN.match(asset_id):
            raise MatrixError(f"Missing or invalid 'id' in '{path}'.")

        if path.name != f"{asset_id}.json":
            raise MatrixError(f"Filename mismatch: '{path}' must be named '{asset_id}.json'.")

        if asset_id in index:
            raise MatrixError(
                f"Duplicate asset ID '{asset_id}' in '{path}' and '{sources[asset_id]}'."
            )

        kind = doc.get("kind", "single")
        if kind == "group":
            validate_group(doc, path)
        elif kind in ("single", "bundle"):
            validate_single_or_bundle(doc, path)
        else:
            raise MatrixError(f"Unsupported kind '{kind}' in '{path}'.")

        index[asset_id] = doc
        sources[asset_id] = path

    return index


def resolve_token(
    token: str,
    index: dict[str, dict],
    stack: tuple[str, ...] = (),
) -> list[dict]:
    if not ID_PATTERN.match(token):
        raise MatrixError(f"Invalid asset token: '{token}'.")

    if token not in index:
        raise MatrixError(f"Unknown matrix asset or group: '{token}'.")

    if token in stack:
        cycle = " -> ".join((*stack, token))
        raise MatrixError(f"Circular group reference detected: {cycle}")

    item = index[token]
    if item.get("kind") == "group":
        expanded: list[dict] = []
        for member in item["assets"]:
            expanded.extend(resolve_token(member, index, (*stack, token)))
        return expanded

    return [item]


def build_matrix(raw_tokens: str, index: dict[str, dict]) -> list[dict]:
    tokens = [tok for tok in re.split(r"[\s,]+", raw_tokens.strip()) if tok]
    if not tokens:
        raise MatrixError("No matrix assets specified. Provide asset/group IDs or 'all'.")

    includes = [tok for tok in tokens if not tok.startswith("!")]
    excludes = [tok[1:] for tok in tokens if tok.startswith("!")]

    if not includes:
        raise MatrixError("At least one positive asset ID or 'all' must be specified.")

    if "all" in includes and len(includes) > 1:
        raise MatrixError(
            "Token 'all' cannot be combined with other positive asset IDs "
            "(exclusions like '!id' are allowed)."
        )

    if includes == ["all"]:
        target_ids = sorted(
            asset_id
            for asset_id, doc in index.items()
            if doc.get("kind", "single") == "single"
        )
    else:
        target_ids = includes

    resolved: list[dict] = []
    for token in target_ids:
        resolved.extend(resolve_token(token, index))

    excluded_ids: set[str] = set()
    for token in excludes:
        for item in resolve_token(token, index):
            excluded_ids.add(item["id"])

    seen: set[str] = set()
    jobs: list[dict] = []
    for job in resolved:
        job_id = job["id"]
        if job_id in excluded_ids or job_id in seen:
            continue
        seen.add(job_id)
        jobs.append({**job, "target_upper": job["target"].upper()})

    if not jobs:
        raise MatrixError("Resolved matrix is empty after applying filters.")

    return jobs


def main() -> int:
    script_dir = Path(__file__).resolve().parent
    asset_dir = Path(os.environ.get("ASSET_DIR", script_dir / "matrix-assets"))
    raw_tokens = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("MATRIX_ASSETS", "")

    try:
        index = load_asset_index(asset_dir)
        jobs = build_matrix(raw_tokens, index)
    except MatrixError as exc:
        fail(str(exc))

    matrix_json = json.dumps(jobs, separators=(",", ":"))
    resolved_ids = ", ".join(job["id"] for job in jobs)

    log(f"Selected {len(jobs)} matrix job(s): {resolved_ids}")
    log(f"Generated matrix payload: {matrix_json}")

    github_output = os.environ.get("GITHUB_OUTPUT")
    if github_output:
        with Path(github_output).open("a", encoding="utf-8") as fh:
            fh.write(f"matrix={matrix_json}\n")
            fh.write(f"job_count={len(jobs)}\n")
    else:
        print(matrix_json)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

