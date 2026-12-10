#!/usr/bin/env bash

## Copyright (C) 2026-2027 tabletseeker <tabletseeker-git@protonmail.com>
## See the LICENSE for conditions of reproduction or redistribution.
## All rights reserved by the repository maintainer

set -o errexit
set -o nounset
set -o pipefail
set -o errtrace
shopt -s inherit_errexit
shopt -s shift_verbose

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly WORKSPACE_DIR="${GITHUB_WORKSPACE:-$(pwd)}"
readonly VM_HELPER="${SCRIPT_DIR}/vm-sync-helper.sh"
readonly VM_RUN="${SCRIPT_DIR}/vm-run.sh"
readonly VM_WORKDIR="/home/debian/build-workspace"
readonly OCI_ARCHIVE="${OCI_ARCHIVE:-${WORKSPACE_DIR}/oci-image.tar.zst}"

main() {
  echo "== Syncing OCI build context into Debian VM =="
  tar --owner=1000 --group=1000 -cf - oci build_sources | \
    "${VM_RUN}" bash -c 'mkdir -p "$1" && tar -xf - -C "$1"' _ "${VM_WORKDIR}"

  echo "== Building Derivative Maker OCI image inside Debian VM =="
  "${VM_RUN}" bash -c 'cd "$1" && ./oci/derivative-maker-oci-run --build-only' _ "${VM_WORKDIR}"

  echo "== Exporting and verifying OCI image archive =="
  "${VM_HELPER}" save-oci-image "${OCI_ARCHIVE}"
  zstd --test --quiet -- "${OCI_ARCHIVE}"
}

main "$@"

