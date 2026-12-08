#!/usr/bin/env bash

## Copyright (C) 2026-2027 tabletseeker <tabletseeker-git@protonmail.com>
## See the LICENSE for conditions of reproduction or redistribution.
## All rights reserved by the repository maintainer

set -o errexit
set -o nounset
set -o pipefail
set -o errtrace
shopt -s inherit_errexit

readonly ARCHIVE_KEYRING="/usr/share/keyrings/debian-archive-keyring.gpg"
readonly REPREPRO_WRAPPER="./packages/kicksecure/developer-meta-files/usr/bin/dm-reprepro-wrapper"
readonly DEFAULT_DEBIAN_URI="https://deb.debian.org/debian"
readonly SNAPSHOT_DEBIAN_URI="https://snapshot.debian.org/archive/debian"

WORK_DIR=""

cleanup() {
  local rc=$?
  [[ -n "${WORK_DIR}" ]] && rm -rf -- "${WORK_DIR}"
  return "${rc}"
}

log() {
  printf '=== %s ===\n' "$*" >&2
}

main() {
  local packages_raw="${SEED_BACKPORT_PACKAGES:-}"
  local suite="${SEED_BACKPORT_SUITE:-trixie-backports}"
  local repo_name="${SEED_REPO_NAME:-kicksecure}"
  local codename="${SEED_REPO_CODENAME:-local}"

  [[ "${ALLOW_REMOTE:-false}" == "false" || "${BUILD_MODE:-}" == "cache" ]] || return 0
  [[ -n "${packages_raw// /}" ]] || return 0

  local -a packages=()
  read -r -a packages <<< "${packages_raw}"

  WORK_DIR="$(mktemp -d)"
  mkdir -p -- "${WORK_DIR}/apt/lists/partial" "${WORK_DIR}/debs"

  local -a apt_opts=(
    -o "Dir::Etc::sourcelist=${WORK_DIR}/apt/sources.list"
    -o "Dir::Etc::sourceparts=/dev/null"
    -o "Dir::State::lists=${WORK_DIR}/apt/lists"
    -o "Acquire::Languages=none"
    -o "APT::Update::Error-Mode=any"
  )

  local repo_uri="${DEFAULT_DEBIAN_URI}"
  if [[ "${BUILD_FRESHNESS:-current}" == "frozen" ]] && [[ -f build_sources/frozen-snapshot-timestamp ]]; then
    local snap_ts
    snap_ts="$(tr -d '[:space:]' < build_sources/frozen-snapshot-timestamp)"
    if [[ "${snap_ts}" =~ ^[0-9]+$ ]]; then
      snap_ts="$(date --utc --date="@${snap_ts}" '+%Y%m%dT%H%M%SZ')"
    fi
    if [[ -n "${snap_ts}" ]]; then
      repo_uri="${SNAPSHOT_DEBIAN_URI}/${snap_ts}"
      apt_opts+=( -o "Acquire::Check-Valid-Until=false" -o "Acquire::Retries=5" )
    fi
  fi

  log "Seeding backport packages into local '${repo_name}' (${suite}): ${packages[*]}"

  printf 'deb [signed-by=%s] %s %s main\n' "${ARCHIVE_KEYRING}" "${repo_uri}" "${suite}" \
    > "${WORK_DIR}/apt/sources.list"

  apt-get "${apt_opts[@]}" update
  ( cd -- "${WORK_DIR}/debs" && apt-get "${apt_opts[@]}" download "${packages[@]}" )

  local deb_file deb_name
  for deb_file in "${WORK_DIR}/debs"/*.deb; do
    deb_name="$(dpkg-deb --field "${deb_file}" Package)"
    derivative_repository_name="${repo_name}" \
      "${REPREPRO_WRAPPER}" remove "${codename}" "${deb_name}" || true
    derivative_repository_name="${repo_name}" \
      "${REPREPRO_WRAPPER}" includedeb "${codename}" "${deb_file}"
  done
}

trap cleanup EXIT

main "$@"

