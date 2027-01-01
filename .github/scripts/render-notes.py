#!/usr/bin/env python3

## Copyright (C) 2026-2027 tabletseeker <tabletseeker-git@protonmail.com>
## See the LICENSE for conditions of reproduction or redistribution.
## All rights reserved by the repository maintainer

from dataclasses import dataclass
import hashlib
import html
import re
import sys
from pathlib import Path
from urllib.parse import quote

CATEGORIES = (
    ("primary", "🏁 Primary Downloads", "Production Image"),
    ("verification", "🔐 OpenPGP & Signature", "Cryptographic Assets"),
    ("checksums", "📋 Checksums", "SHA-512 Checksums"),
    ("torrents", "🧲 Torrents", "Torrent File"),
    ("buildinfo", "ℹ️ Build Information", "Build Metadata"),
)

PRIMARY_SUFFIXES = (
    ".qcow2.libvirt.xz",
    ".raw.libvirt.xz",
    ".iso",
    ".ova",
    ".vdi",
    ".vmdk",
    ".img",
    ".raw",
    ".xz",
)
PRIMARY_SUFFIXES_LOWER = tuple(s.lower() for s in PRIMARY_SUFFIXES)

ARCHITECTURES = ("Intel_AMD64", "ARM64", "amd64", "arm64")
ARCHITECTURE_PATTERN = "|".join(re.escape(arch) for arch in ARCHITECTURES)

LABEL_RE = re.compile(
    rf"^(?P<label>.+)-"
    rf"(?P<version>[A-Za-z0-9][A-Za-z0-9.+~_-]*)\."
    rf"(?P<architecture>{ARCHITECTURE_PATTERN})$",
    flags=re.IGNORECASE,
)
TABLE_SEP_RE = re.compile(r"^\|[\s:|-]+\|$")
SPLIT_PART_RE = re.compile(r"\.part_[^.]+$")
HEX_ASC_RE = re.compile(r"[0-9a-f]{40}\.asc")

SKIP_SUPPORT_FILES = frozenset({
    "derivative.asc",
    "derivative-maker-openpgp.asc",
    "kicksecure-developer-patrick.asc",
    "whonix-developer-patrick.asc",
    "mullvad-keyring.asc",
    "oracle_vbox_2016.asc",
    "tbb-team.asc",
    "torprojectarchive.asc",
})

KEY_FILES = frozenset({
    "whonix-developer-tabletseeker.asc",
    "whonix-cloud-signify.pub",
})


@dataclass(frozen=True)
class Asset:
    path: Path
    name: str
    original_name: str
    label: str | None
    category: str
    size_str: str

    @classmethod
    def from_path(cls, path: Path) -> "Asset":
        name = path.name
        orig = SPLIT_PART_RE.sub("", name)
        return cls(
            path=path,
            name=name,
            original_name=orig,
            label=extract_product_label(orig),
            category=classify_asset(orig),
            size_str=format_size(path.stat().st_size),
        )


def should_skip_file(name: str) -> bool:
    """Return True for internal build-support keyrings excluded from release."""
    lowered = name.lower()
    return lowered in SKIP_SUPPORT_FILES or bool(HEX_ASC_RE.fullmatch(lowered))


def is_primary(original_name: str) -> bool:
    if original_name.startswith("derivative-maker-source-"):
        return False
    return original_name.lower().endswith(PRIMARY_SUFFIXES_LOWER)


def extract_product_label(original_name: str) -> str | None:
    """Infer a product label from an unsplit primary asset filename."""
    if not is_primary(original_name):
        return None

    lowered = original_name.lower()
    suffix = next(s for s in PRIMARY_SUFFIXES_LOWER if lowered.endswith(s))
    match = LABEL_RE.match(original_name[: -len(suffix)])
    return match.group("label") if match else None


def classify_asset(original_name: str) -> str:
    lowered = original_name.lower()
    if lowered.endswith((".asc", ".sig", ".pub")):
        return "verification"
    if lowered.endswith(".sha512sums"):
        return "checksums"
    if lowered.endswith(".torrent"):
        return "torrents"
    if lowered.endswith((".dm-buildinfo", ".cdx.json")):
        return "buildinfo"
    if is_primary(original_name):
        return "primary"
    return "buildinfo"


def format_size(num_bytes: int) -> str:
    value = float(num_bytes)
    for unit in ("B", "K", "M", "G", "T"):
        if value < 1024 or unit == "T":
            return f"{value:.0f}{unit}" if unit == "B" else f"{value:.1f}{unit}"
        value /= 1024
    return f"{value:.1f}T"


def compute_digests(path: Path, *algorithms: str) -> dict[str, str]:
    """Compute one or more digests in a single sequential file read."""
    hashers = {alg: hashlib.new(alg) for alg in algorithms}
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            for hasher in hashers.values():
                hasher.update(chunk)
    return {alg: hasher.hexdigest() for alg, hasher in hashers.items()}


def load_verified_sha512s(staging_dir: Path) -> dict[str, str]:
    """Read pre-verified SHA-512 hashes from *.sha512sums files in staging."""
    hashes: dict[str, str] = {}
    for sha_file in sorted(staging_dir.glob("*.sha512sums")):
        for line in sha_file.read_text(encoding="utf-8").splitlines():
            parts = line.split(maxsplit=1)
            if len(parts) == 2 and len(parts[0]) == 128:
                hashes[parts[1].lstrip("*").strip()] = parts[0].lower()
    return hashes


def format_link(path: Path, release_url: str) -> str:
    label = path.name.replace("|", r"\|").replace("`", r"\`")
    url = f"{release_url}/{quote(path.name, safe='-._~')}"
    return f"[`{label}`]({url})"


def artifact_badge(original_name: str) -> str:
    lowered = original_name.lower()
    if ".qcow2.libvirt.xz" in lowered:
        return "⚡ KVM"
    if lowered.endswith(".iso"):
        return "💿 ISO"
    if lowered.endswith(".ova"):
        return "🧊 VBX"
    return "📦 Download"

def parse_manifest_note(note_path: Path) -> tuple[str, list[tuple[str, str]]]:
    """Parse key-value rows from a worker's *-release-notes.md manifest."""
    text = note_path.read_text(encoding="utf-8")
    summary_match = re.search(r"<summary>(?P<summary>.*?)</summary>", text)
    summary = summary_match.group("summary").strip() if summary_match else note_path.stem

    rows: list[tuple[str, str]] = []
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped.startswith("|") or TABLE_SEP_RE.match(stripped):
            continue
        cells = [c.strip() for c in re.split(r"(?<!\\)\|", stripped.strip("|"))]
        if len(cells) >= 2 and cells[0] != "Parameter":
            rows.append((cells[0], cells[1]))
    return summary, rows


def render_grouped_manifests(notes_root: Path) -> None:
    """Group per-worker manifests by Flavor + Version into single collapsible blocks."""
    note_files = sorted(notes_root.glob("*-release-notes.md"))
    if not note_files:
        return

    grouped: dict[str, list[list[tuple[str, str]]]] = {}
    for note_file in note_files:
        summary, rows = parse_manifest_note(note_file)
        row_map = {k.strip("*"): v for k, v in rows}
        flavor = row_map.get("Flavor Configuration", "").strip("`")
        group_key = flavor if flavor else summary
        grouped.setdefault(group_key, []).append(rows)

    print("### 🛠️ Build Manifest\n")
    for group_key in sorted(grouped, key=str.casefold):
        escaped_group = html.escape(group_key, quote=True)
        print(f"<details>\n<summary>{escaped_group}</summary>\n<br>\n")

        param_order: list[str] = []
        values_by_param: dict[str, list[str]] = {}
        for rows in grouped[group_key]:
            for param, value in rows:
                if param not in values_by_param:
                    param_order.append(param)
                    values_by_param[param] = []
                if value not in values_by_param[param]:
                    values_by_param[param].append(value)

        print("| Parameter | Build Option |")
        print("| :--- | :--- |")
        for param in param_order:
            print(f"| {param} | {', '.join(values_by_param[param])} |")
        print("\n</details>\n")

    print("---\n")


def group_assets_by_label(assets: list[Asset]) -> tuple[list[str], dict[str, list[Asset]], list[Asset]]:
    labels = sorted(
        {a.label for a in assets if a.label is not None},
        key=str.casefold,
    )
    labels_by_length = sorted(labels, key=len, reverse=True)
    by_label: dict[str, list[Asset]] = {label: [] for label in labels}
    support_files: list[Asset] = []

    for asset in assets:
        matched = next(
            (
                lbl
                for lbl in labels_by_length
                if asset.name.casefold().startswith(lbl.casefold())
                and len(asset.name) > len(lbl)
                and asset.name[len(lbl)] in "-."
            ),
            None,
        )
        if matched is not None:
            by_label[matched].append(asset)
        else:
            support_files.append(asset)

    return labels, by_label, support_files


def render_downloads(
    labels: list[str],
    by_label: dict[str, list[Asset]],
    support_files: list[Asset],
    release_url: str,
) -> dict[str, str]:
    sha512_cache: dict[str, str] = {}

    print("### 📦 Downloads\n")
    for label in labels:
        escaped_label = html.escape(label, quote=True)
        print(f"<details>\n<summary>🗂️ {escaped_label}</summary>\n<br>\n")

        for category_key, title, heading in CATEGORIES:
            selected = [a for a in by_label[label] if a.category == category_key]
            print(f"<details>\n<summary>{title}</summary>\n")

            if not selected:
                print("No files in this category.\n")
            elif category_key == "primary":
                print("| Artifact | Production Image | Size | SHA-256 |")
                print("|---|---|---:|---|")
                for asset in selected:
                    digests = compute_digests(asset.path, "sha256", "sha512")
                    sha512_cache[asset.name] = digests["sha512"]
                    print(
                        f"| {artifact_badge(asset.original_name)} | {format_link(asset.path, release_url)} "
                        f"| {asset.size_str} | `{digests['sha256']}` |"
                    )
                print()
            else:
                print(f"| {heading} | Size |")
                print("|---|---:|")
                for asset in selected:
                    print(f"| {format_link(asset.path, release_url)} | {asset.size_str} |")
                print()

            print("</details>\n")

        print("</details>\n")

    print("<details>\n<summary>📄 Support Files</summary>\n")
    if support_files:
        print("| File | Size |")
        print("|---|---:|")
        for asset in support_files:
            print(f"| {format_link(asset.path, release_url)} | {asset.size_str} |")
        print()
    else:
        print("No support files.\n")
    print("</details>\n")

    return sha512_cache


def render_quick_checksums(
    assets: list[Asset],
    verified_sha512s: dict[str, str],
    sha512_cache: dict[str, str],
) -> None:
    quick_hashes: dict[str, str] = {}

    for asset in assets:
        is_source = (
            asset.original_name.startswith("derivative-maker-source-")
            and asset.original_name.lower().endswith(".xz")
        )
        is_key = asset.name.lower() in KEY_FILES

        if asset.label is not None:
            if asset.original_name in verified_sha512s:
                quick_hashes[asset.original_name] = verified_sha512s[asset.original_name]
            else:
                quick_hashes[asset.name] = (
                    sha512_cache.get(asset.name)
                    or compute_digests(asset.path, "sha512")["sha512"]
                )
        elif is_source or is_key:
            quick_hashes[asset.name] = (
                verified_sha512s.get(asset.name)
                or compute_digests(asset.path, "sha512")["sha512"]
            )

    print("### 🔢 Quick SHA-512 Checksums\n")
    print(
        "Verify all images and source archives using the provided hashes, "
        "signatures and keys.\n"
    )
    print("```text")
    for name in sorted(quick_hashes):
        print(f"{quick_hashes[name]}  {name}")
    print("```")


def main() -> int:
    if len(sys.argv) not in (4, 5):
        raise SystemExit(
            "Usage: render-notes.py STAGING_DIR GIT_URL RELEASE_TAG [NOTES_DIR]"
        )

    staging = Path(sys.argv[1])
    release_url = (
        f"{sys.argv[2].rstrip('/')}/releases/download/"
        f"{quote(sys.argv[3], safe='-._~')}"
    )
    notes_dir = Path(sys.argv[4]) if len(sys.argv) == 5 else None

    if notes_dir is not None and notes_dir.is_dir():
        render_grouped_manifests(notes_dir)

    assets = [
        Asset.from_path(path)
        for path in sorted(staging.iterdir())
        if path.is_file() and not should_skip_file(path.name)
    ]

    verified_sha512s = load_verified_sha512s(staging)
    labels, by_label, support_files = group_assets_by_label(assets)
    sha512_cache = render_downloads(labels, by_label, support_files, release_url)
    render_quick_checksums(assets, verified_sha512s, sha512_cache)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

