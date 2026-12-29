#!/usr/bin/env python3

## Copyright (C) 2026-2027 tabletseeker <tabletseeker-git@protonmail.com>
## See the LICENSE for conditions of reproduction or redistribution.
## All rights reserved by the repository maintainer

import hashlib
import html
import re
import sys
from pathlib import Path
from urllib.parse import quote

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

ARCHITECTURES = ("Intel_AMD64", "ARM64", "amd64", "arm64")
ARCHITECTURE_PATTERN = "|".join(re.escape(arch) for arch in ARCHITECTURES)

SKIP_SUPPORT_FILES = {
    "derivative.asc",
    "derivative-maker-openpgp.asc",
    "kicksecure-developer-patrick.asc",
    "whonix-developer-patrick.asc",
    "mullvad-keyring.asc",
    "oracle_vbox_2016.asc",
    "tbb-team.asc",
    "torprojectarchive.asc",
}


def should_skip_file(name):
    """Return True for internal build-support keyrings excluded from release."""
    lowered = name.lower()
    if lowered in SKIP_SUPPORT_FILES:
        return True
    return bool(re.fullmatch(r"[0-9a-f]{40}\.asc", lowered))


def unsplit(name):
    """Return the original asset name for a GNU split part."""
    return re.sub(r"\.part_[^.]+$", "", name)


def is_primary(name):
    original_name = unsplit(name)

    if original_name.startswith("derivative-maker-source-"):
        return False

    return original_name.lower().endswith(
        tuple(suffix.lower() for suffix in PRIMARY_SUFFIXES)
    )


def product_label(name):
    """Infer a product label from a primary asset filename."""
    if not is_primary(name):
        return None

    original_name = unsplit(name)
    suffix = next(
        suffix
        for suffix in PRIMARY_SUFFIXES
        if original_name.lower().endswith(suffix.lower())
    )
    stem = original_name[:-len(suffix)]

    match = re.match(
        rf"^(?P<label>.+)-"
        rf"(?P<version>[A-Za-z0-9][A-Za-z0-9.+~_-]*)\."
        rf"(?P<architecture>{ARCHITECTURE_PATTERN})$",
        stem,
        flags=re.IGNORECASE,
    )
    return match.group("label") if match else None


def category(name):
    original_name = unsplit(name).lower()

    if original_name.endswith((".asc", ".sig", ".pub")):
        return "verification"
    if original_name.endswith(".sha512sums"):
        return "checksums"
    if original_name.endswith(".torrent"):
        return "torrents"
    if original_name.endswith((".dm-buildinfo", ".cdx.json")):
        return "buildinfo"
    if is_primary(name):
        return "primary"
    return "buildinfo"


def size(path):
    value = path.stat().st_size
    for unit in ("B", "K", "M", "G", "T"):
        if value < 1024 or unit == "T":
            if unit == "B":
                return f"{value:.0f}{unit}"
            return f"{value:.1f}{unit}"
        value /= 1024


def digest(path, algorithm):
    result = hashlib.new(algorithm)
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            result.update(chunk)
    return result.hexdigest()


def markdown_name(name):
    return name.replace("|", r"\|").replace("`", r"\`")


def link(path):
    label = markdown_name(path.name)
    url = f"{release_url}/{quote(path.name, safe='-._~')}"
    return f"[`{label}`]({url})"


def artifact_type(name):
    lowered_name = unsplit(name).lower()
    if ".qcow2.libvirt.xz" in lowered_name:
        return "⚡ KVM"
    if lowered_name.endswith(".iso"):
        return "💿 ISO"
    if lowered_name.endswith(".ova"):
        return "🧊 VBX"
    return "📦 Download"


def parse_manifest_note(note_path):
    """Parse key-value rows from a worker's *-release-notes.md manifest."""
    text = note_path.read_text(encoding="utf-8")
    summary_match = re.search(r"<summary>(?P<summary>.*?)</summary>", text)
    summary = summary_match.group("summary").strip() if summary_match else note_path.stem

    rows = []
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped.startswith("|") or stripped.startswith("| Parameter") or stripped.startswith("|---"):
            continue
        cells = [cell.strip() for cell in stripped.strip("|").split("|")]
        if len(cells) >= 2:
            rows.append((cells[0], cells[1]))
    return summary, rows


def render_grouped_manifests(notes_root):
    """Group per-worker manifests by Flavor + Version into single collapsible blocks."""
    note_files = sorted(notes_root.glob("*-release-notes.md"))
    if not note_files:
        return

    grouped = {}
    for note_file in note_files:
        summary, rows = parse_manifest_note(note_file)
        row_map = {k.strip("*"): v for k, v in rows}
        flavor = row_map.get("Flavor Configuration", "").strip("`")
        version = row_map.get("Release Version Tag", "").strip("`")
        group_key = f"{flavor} {version}".strip() if flavor else summary
        grouped.setdefault(group_key, []).append((summary, rows))

    print("### 🛠️ Build Manifest\n")
    for group_key in sorted(grouped, key=str.casefold):
        entries = grouped[group_key]
        escaped_group = html.escape(group_key, quote=True)
        print(f"<details>\n<summary>{escaped_group}</summary>\n<br>\n")

        if len(entries) == 1:
            _, rows = entries[0]
            print("| Parameter | Build Option |")
            print("| :--- | :--- |")
            for param, value in rows:
                print(f"| {param} | {value} |")
            print()
        else:
            param_order = []
            values_by_param = {}
            for _, rows in entries:
                for param, value in rows:
                    if param not in values_by_param:
                        param_order.append(param)
                        values_by_param[param] = []
                    if value not in values_by_param[param]:
                        values_by_param[param].append(value)

            print("| Parameter | Build Option |")
            print("| :--- | :--- |")
            for param in param_order:
                combined = ", ".join(values_by_param[param])
                print(f"| {param} | {combined} |")
            print()

        print("</details>\n")

    print("---\n")


if notes_dir is not None and notes_dir.is_dir():
    render_grouped_manifests(notes_dir)

files = sorted(
    path
    for path in staging.iterdir()
    if path.is_file() and not should_skip_file(path.name)
)

labels = sorted(
    {
        label
        for path in files
        if (label := product_label(path.name)) is not None
    },
    key=str.casefold,
)

files_by_label = {label: [] for label in labels}
support_files = []
labels_by_length = sorted(labels, key=len, reverse=True)

for path in files:
    matched_label = next(
        (
            label
            for label in labels_by_length
            if path.name.casefold().startswith(label.casefold())
            and len(path.name) > len(label)
            and path.name[len(label)] in "-."
        ),
        None,
    )

    if matched_label is not None:
        files_by_label[matched_label].append(path)
    else:
        support_files.append(path)

print("### 📦 Downloads\n")

for label in labels:
    label_files = sorted(files_by_label[label])
    escaped_label = html.escape(label, quote=True)

    print(
        f"<details>\n"
        f"<summary>🗂️ {escaped_label}</summary>\n"
        f"<br>\n"
    )

    for category_key, title, heading in CATEGORIES:
        selected = [
            path for path in label_files
            if category(path.name) == category_key
        ]

        print(f"<details>\n<summary>{title}</summary>\n")

        if not selected:
            print("No files in this category.\n")
        elif category_key == "primary":
            print("| Artifact | Production Image | Size | SHA-256 |")
            print("|---|---|---:|---|")
            for path in selected:
                print(
                    f"| {artifact_type(path.name)} | {link(path)} "
                    f"| {size(path)} | `{digest(path, 'sha256')}` |"
                )
            print()
        else:
            print(f"| {heading} | Size |")
            print("|---|---:|")
            for path in selected:
                print(f"| {link(path)} | {size(path)} |")
            print()

        print("</details>\n")

    print("</details>\n")

print("<details>\n<summary>📄 Support Files</summary>\n")

if support_files:
    print("| File | Size |")
    print("|---|---:|")
    for path in sorted(support_files):
        print(f"| {link(path)} | {size(path)} |")
    print()
else:
    print("No support files.\n")

print("</details>\n")

important = {
    path.name
    for path in files
    if product_label(path.name) is not None
    or (
        path.name.startswith("derivative-maker-source-")
        and path.name.lower().endswith(".xz")
    )
    or path.name.lower() in {
        "whonix-developer-tabletseeker.asc",
        "whonix-cloud-signify.pub",
    }
}

print("### 🔢 Quick SHA-512 Checksums\n")
print(
    "Verify all images and source archives using the provided hashes, "
    "signatures and keys.\n"
)
print("```text")
for name in sorted(important):
    print(f"{digest(staging / name, 'sha512')}  {name}")
print("```")

