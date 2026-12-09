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
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
readonly OCI_USER="user"
readonly DM_CONFIG_DIR="/home/${OCI_USER}/buildconfig.d"
readonly CI_CACHE_DIR="/home/${OCI_USER}/.cache"
readonly CI_SOURCES_FILE="${CI_CACHE_DIR}/ci-debian-primary.sources"
readonly CI_OVERRIDE_CONF="${DM_CONFIG_DIR}/30_ci-override.conf"

readonly CACHE_SKIP_STEPS=(
  1100_sanity-tests
  1300_cowbuilder-setup
  1400_local-dependencies
  1600_export-libvirt-xml
  1700_create-vm-text
  2100_create-debian-packages
  3400_copy-vms-into-raw
  4300_run-chroot-scripts-post-d
  4310_convert-raw-to-iso
  4350_reimage-raw-reproducible
  4400_convert-raw-to-qcow2
  4600_create-vbox-vm
  4600_export-utm-packages
  5100_create-report
  5200_prepare-release
)

is_standalone_whonix_flavor() {
  local -a flavors=()
  read -r -a flavors <<< "${flavors_list:-}"
  (( ${#flavors[@]} == 1 )) && [[ "${flavors[0]}" == whonix-gateway-* || "${flavors[0]}" == whonix-workstation-* ]]
}

write_apt_sources() {
  local freshness="${BUILD_FRESHNESS:-current}"

  if [[ "${freshness}" == "frozen" ]]; then
    local raw_epoch snap_ts
    raw_epoch="$(tr -d '[:space:]' < "${REPO_ROOT}/build_sources/frozen-snapshot-timestamp")"
    snap_ts="$(date --utc --date="@${raw_epoch}" '+%Y%m%dT%H%M%SZ')"

    sed "s/XXX_TS_XXX/${snap_ts}/g" \
      "${REPO_ROOT}/build_sources/debian_stable_frozen_clearnet.sources.in" > "${CI_SOURCES_FILE}"

    cat << EOF >> "${CI_SOURCES_FILE}"

Types: deb
URIs: http://127.0.0.1:9977/debian-frozen/${snap_ts}
Suites: trixie-backports
Components: main contrib non-free non-free-firmware
Enabled: yes
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
  else
    sed '/Suites: trixie-backports/,/Enabled: no/ s/Enabled: no/Enabled: yes/' \
      "${REPO_ROOT}/build_sources/debian_stable_current_clearnet.sources" > "${CI_SOURCES_FILE}"
  fi
}

write_buildconfig_overrides() {
  local freshness="${BUILD_FRESHNESS:-current}"
  local -a skip_steps=()

  sudo ln -sf /bin/true /usr/local/bin/dm-upload-images

  cat << EOF > "${CI_OVERRIDE_CONF}"
#!/bin/bash
export rsync_cmd="true"
export signing_key_email="${DEBEMAIL:-}"
export dist_build_apt_freshness_selected="${freshness}"
export dist_build_sources_list_primary="${CI_SOURCES_FILE}"
EOF

  if [[ "${BUILD_MODE:-}" == "cache" ]]; then
    sudo ln -sf /bin/true /usr/local/bin/dm-prepare-release
    skip_steps+=("${CACHE_SKIP_STEPS[@]}")
  elif is_standalone_whonix_flavor; then
    skip_steps+=("5200_prepare-release")
  fi

  if (( ${#skip_steps[@]} > 0 )); then
    printf 'export SKIP_SCRIPTS="${SKIP_SCRIPTS:-} %s "\n' "${skip_steps[*]}" >> "${CI_OVERRIDE_CONF}"
  fi
}

main() {
  mkdir -p -- "${DM_CONFIG_DIR}" "${CI_CACHE_DIR}"
  chmod 700 -- "${DM_CONFIG_DIR}" "${CI_CACHE_DIR}"

  cd -- "${REPO_ROOT}"
  write_apt_sources
  write_buildconfig_overrides

  printf 'INFO: Buildconfig setup complete.\n'
}

main "$@"

