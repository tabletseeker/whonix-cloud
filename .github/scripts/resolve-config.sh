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

: "${EVENT_NAME:?EVENT_NAME is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

# 1. Resolve build_mode from schedule or manual input
case "${EVENT_NAME}:${EVENT_SCHEDULE:-}" in
  "schedule:0 6 * * *") build_mode="nightly" ;;
  "schedule:30 2 * * 1") build_mode="cache" ;;
  "schedule:"*)
    echo "Unsupported schedule: ${EVENT_SCHEDULE:-<empty>}" >&2
    exit 1
    ;;
  *)
    build_mode="${INPUT_BUILD_MODE:-release}"
    ;;
esac

# 2. Set baseline defaults per mode
matrix_assets="all"
release_name="Production Release:"
freshness="frozen"
allow_untagged="false"
allow_uncommitted="false"
remote_derivative_packages="false"

case "${build_mode}" in
  nightly)
    matrix_assets="kicksecure-cli-amd64-vm kicksecure-lxqt-amd64-vm whonix-gateway-cli-amd64-vm whonix-gateway-lxqt-amd64-vm whonix-workstation-cli-amd64-vm whonix-workstation-lxqt-amd64-vm"
    release_name="Nightly Build:"
    freshness="current"
    ;;
  cache)
    matrix_assets="current-cache-amd64"
    freshness="current"
    allow_untagged="true"
    allow_uncommitted="true"
    remote_derivative_packages="true"
    ;;
  test)
    matrix_assets="cli-vm-amd64"
    release_name="Test Build:"
    freshness="current"
    ;;
esac

# 3. Apply explicit manual overrides on workflow_dispatch
if [[ "${EVENT_NAME}" == "workflow_dispatch" ]]; then
  matrix_assets="${INPUT_MATRIX_ASSETS:-${matrix_assets}}"
  release_name="${INPUT_RELEASE_NAME:-${release_name}}"
  freshness="${INPUT_FRESHNESS:-${freshness}}"
  allow_untagged="${INPUT_ALLOW_UNTAGGED:-${allow_untagged}}"
  allow_uncommitted="${INPUT_ALLOW_UNCOMMITTED:-${allow_uncommitted}}"
  remote_derivative_packages="${INPUT_REMOTE_DERIVATIVE_PACKAGES:-${remote_derivative_packages}}"
fi

version_prefix="${INPUT_VERSION_PREFIX:-${DEFAULT_VERSION_PREFIX:-}}"
version_override="${INPUT_VERSION_OVERRIDE:-}"
debfullname="${INPUT_DEBFULLNAME:-tabletseeker-ci}"
debemail="${INPUT_DEBEMAIL:-tabletseeker-ci@github.com}"
cleanup="${INPUT_CLEANUP:-false}"

cat <<EOF >> "${GITHUB_OUTPUT}"
build_mode=${build_mode}
matrix_assets=${matrix_assets}
version_prefix=${version_prefix}
version_override=${version_override}
release_name=${release_name}
freshness=${freshness}
allow_untagged=${allow_untagged}
allow_uncommitted=${allow_uncommitted}
remote_derivative_packages=${remote_derivative_packages}
debfullname=${debfullname}
debemail=${debemail}
cleanup=${cleanup}
EOF

