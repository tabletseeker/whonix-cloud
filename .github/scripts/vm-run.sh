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

readonly WORKSPACE_DIR="${GITHUB_WORKSPACE:-$(pwd)}"
readonly SSH_KEY="${SSH_KEY:-${WORKSPACE_DIR}/id_ed25519}"
readonly SSH_PORT="${SSH_PORT:-2222}"
readonly SSH_TARGET="${SSH_TARGET:-debian@127.0.0.1}"

readonly DEFAULT_VARS=(
  BUILD_MODE
  BUILD_ARCH
  BUILD_TYPE
  DEBFULLNAME
  DEBEMAIL
  BUILD_FRESHNESS
  ALLOW_UNTAGGED
  ALLOW_UNCOMMITTED
  ALLOW_REMOTE
  ENGINE
  RELEASE_TAG
  CHOSEN_VERSION
  GIT_URL
  GIT_BRANCH
  GITHUB_SHA
  INTERACTIVE
  DERIVATIVE_APT_REPOSITORY_OPTS
  flavor_meta_packages_to_install
  install_package_list
  flavors_list
  dist_build_target_arch
  dist_build_multi_target_list
  dist_build_version_type
  dist_build_freshness
)

main() {
  local -a remote_cmd=(
    env
    "XDG_RUNTIME_DIR=/run/user/1000"
    "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
    "PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  )
  local var

  for var in "${DEFAULT_VARS[@]}"; do
    [[ -n "${!var:-}" ]] && remote_cmd+=("${var}=${!var}")
  done

  if (( $# > 0 )); then
    remote_cmd+=("$@")
  else
    remote_cmd+=(bash -s)
  fi

  ssh \
    -i "${SSH_KEY}" \
    -p "${SSH_PORT}" \
    -o BatchMode=yes \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o LogLevel=ERROR \
    -o ConnectTimeout=15 \
    -o ConnectionAttempts=5 \
    "${SSH_TARGET}" \
    "$(printf '%q ' "${remote_cmd[@]}")"
}

main "$@"

