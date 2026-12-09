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
readonly CI_TAIL="${SCRIPT_DIR}/ci-log-tail.py"
readonly BUILD_LOG="${WORKSPACE_DIR}/build.log"
readonly BOOT_VM="${SCRIPT_DIR}/vm-boot.sh"

main() {
  local -a tail_args

  case "${BUILD_MODE:-}" in
    test) tail_args=(25 5) ;;
    *)    tail_args=(15 3) ;;
  esac

  "${BOOT_VM}"
  "${VM_HELPER}" restore-cache "${WORKSPACE_DIR}/approx-cache.tar.zst"
  "${VM_HELPER}" restore-oci-image "${WORKSPACE_DIR}/oci-image.tar.zst"

  echo "== Host runner: Executing deployment pipeline =="
  "${SCRIPT_DIR}/vm-run.sh" < "${SCRIPT_DIR}/vm-build.sh" 2>&1 | "${CI_TAIL}" "${BUILD_LOG}" "${tail_args[@]}"

  echo "== Workspace artifact build block completed. Keeping VM alive for extraction phase =="
}

main "$@"

