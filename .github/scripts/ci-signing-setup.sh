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
SIGNIFY_DIR="/home/${OCI_USER}/.signify"
DM_CONFIG_DIR="/home/${OCI_USER}/buildconfig.d"
SSH_DIR="/home/${OCI_USER}/.ssh"

mkdir -p "${SIGNIFY_DIR}" "${DM_CONFIG_DIR}" "${SSH_DIR}"
chmod -R 700 "${SIGNIFY_DIR}" "${DM_CONFIG_DIR}" "${SSH_DIR}"

cd "${REPO_ROOT}"

if [[ -z "${RELEASE_TAG:-}" ]]; then
  echo "ERROR: RELEASE_TAG must be provided by the workflow." >&2
  exit 1
fi

if ! git -C "${REPO_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "CRITICAL ERROR: ${REPO_ROOT} is not a valid git work tree." >&2
  exit 1
fi

if [[ "${ALLOW_UNCOMMITTED:-false}" != "true" ]]; then
  if ! git -C "${REPO_ROOT}" diff --quiet --ignore-submodules --exit-code; then
    echo "CRITICAL ERROR: repo is dirty; refusing to create a release tag." >&2
    git -C "${REPO_ROOT}" status --short >&2 || true
    exit 1
  fi
fi

# Generate throwaway keys.
echo "INFO: Generating throwaway build signing keys via signing-key-create..."
"${REPO_ROOT}/help-steps/signing-key-create"

# Buildconfig CI setup
cat << EOF > "${DM_CONFIG_DIR}/30_ci-override.conf"
#!/bin/bash

export rsync_cmd="true"
export signing_key_email="${DEBEMAIL:-}"
EOF

if [[ "${BUILD_MODE:-}" == "cache" ]]; then
  cat << 'EOF' >> "${DM_CONFIG_DIR}/30_ci-override.conf"
export make_use_cowbuilder="false"
export SKIP_SCRIPTS="${SKIP_SCRIPTS:-} 1100_sanity-tests 1130_cowbuilder-setup 1300_create-debian-packages 1550_copy-vms-into-raw 1600_export-libvirt-xml 1700_create-vm-text 2300_run-chroot-scripts-post-d 4310_convert-raw-to-iso 4350_reimage-raw-reproducible 4400_convert-raw-to-qcow2 4600_create-vbox-vm 4600_export-utm-packages 5100_create-report 5200_prepare-release dm-prepare-release dm-upload-images "
EOF
  echo "INFO: cache mode detected; skipping tag signing and git_sanity_test."
  exit 0
fi

# Configure repo-local git using upstream sq-git-wrapper and DEBEMAIL.
git -C "${REPO_ROOT}" config user.name "${DEBFULLNAME}"
git -C "${REPO_ROOT}" config user.email "${DEBEMAIL}"
git -C "${REPO_ROOT}" config gpg.format "openpgp"
git -C "${REPO_ROOT}" config gpg.openpgp.program "${REPO_ROOT}/help-steps/sq-git-wrapper"
git -C "${REPO_ROOT}" config user.signingkey "${DEBEMAIL}"
git -C "${REPO_ROOT}" config commit.gpgsign true
git -C "${REPO_ROOT}" config tag.gpgSign true

# Ensure RELEASE_TAG is the sole tag pointing at HEAD so git_sanity_test is happy.
while IFS= read -r existing_tag; do
  [[ -z "${existing_tag}" || "${existing_tag}" == "${RELEASE_TAG}" ]] && continue
  echo "INFO: Removing extra local tag '${existing_tag}' at HEAD."
  git -C "${REPO_ROOT}" tag -d "${existing_tag}" >/dev/null
done < <(git -C "${REPO_ROOT}" for-each-ref --points-at=HEAD --format='%(refname:strip=2)' refs/tags)

head_commit="$(git -C "${REPO_ROOT}" rev-parse HEAD)"
echo "INFO: Signing tag '${RELEASE_TAG}' onto HEAD (${head_commit})"
git -C "${REPO_ROOT}" tag -s -f -m "${BUILD_MODE}: ${RELEASE_TAG}" "${RELEASE_TAG}" HEAD

# Verify the tag.
git -C "${REPO_ROOT}" tag -v "${RELEASE_TAG}"

# Fail-fast repo signing health-check if the repository includes the helper.
cd "${REPO_ROOT}"

if [[ -x "${REPO_ROOT}/help-steps/signing-key-test" ]]; then
    echo "INFO: Running signing-key-test"
    ./help-steps/signing-key-test
fi

echo "INFO: signing setup complete."

