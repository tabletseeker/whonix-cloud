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

SOURCE_DIR="$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" && pwd )"
REPO_ROOT="$( cd -- "${SOURCE_DIR}/../.." && pwd )"
OCI_USER="user"
DM_CONFIG_DIR="/home/${OCI_USER}/buildconfig.d"
CI_SOURCES_FILE="/home/${OCI_USER}/.cache/ci-debian-primary.sources"

mkdir -p "${DM_CONFIG_DIR}" "/home/${OCI_USER}/.cache"
chmod -R 700 "${DM_CONFIG_DIR}" "/home/${OCI_USER}/.cache"

cd "${REPO_ROOT}"

# Buildconfig CI setup
if [[ "${BUILD_FRESHNESS:-current}" == "frozen" ]]; then
  SNAP_TS="$(date --utc --date="@$(tr -d '[:space:]' < "${REPO_ROOT}/build_sources/frozen-snapshot-timestamp")" '+%Y%m%dT%H%M%SZ')"
  sed "s/XXX_TS_XXX/${SNAP_TS}/g" "${REPO_ROOT}/build_sources/debian_stable_frozen_clearnet.sources.in" > "${CI_SOURCES_FILE}"
  cat << EOF >> "${CI_SOURCES_FILE}"

Types: deb
URIs: http://127.0.0.1:9977/debian-frozen/${SNAP_TS}
Suites: trixie-backports
Components: main contrib non-free non-free-firmware
Enabled: yes
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
else
  sed '/Suites: trixie-backports/,/Enabled: no/ s/Enabled: no/Enabled: yes/' \
      "${REPO_ROOT}/build_sources/debian_stable_current_clearnet.sources" > "${CI_SOURCES_FILE}"
fi

cat << EOF > "${DM_CONFIG_DIR}/30_ci-override.conf"
#!/bin/bash
export rsync_cmd="true"
export signing_key_email="${DEBEMAIL:-}"
export dist_build_apt_freshness_selected="${BUILD_FRESHNESS:-current}"
export dist_build_sources_list_primary="${CI_SOURCES_FILE}"
EOF

if [[ "${BUILD_MODE:-}" == "cache" ]]; then
  sudo ln -sf /bin/true /usr/local/bin/dm-prepare-release
  sudo ln -sf /bin/true /usr/local/bin/dm-upload-images
  cat << 'EOF' >> "${DM_CONFIG_DIR}/30_ci-override.conf"
export SKIP_SCRIPTS="${SKIP_SCRIPTS:-} 1100_sanity-tests 1300_cowbuilder-setup 1400_local-dependencies 1600_export-libvirt-xml 1700_create-vm-text 2100_create-debian-packages 3400_copy-vms-into-raw 4300_run-chroot-scripts-post-d 4310_convert-raw-to-iso 4350_reimage-raw-reproducible 4400_convert-raw-to-qcow2 4600_create-vbox-vm 4600_export-utm-packages 5100_create-report 5200_prepare-release "
EOF
fi

echo "INFO: Buildconfig setup complete."

