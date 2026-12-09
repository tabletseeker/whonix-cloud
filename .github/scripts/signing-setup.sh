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
readonly SIGNIFY_DIR="/home/${OCI_USER}/.signify"
readonly SSH_DIR="/home/${OCI_USER}/.ssh"

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

validate_repository() {
  [[ -n "${RELEASE_TAG:-}" ]] || die "RELEASE_TAG must be provided by the workflow."

  git -C "${REPO_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || die "${REPO_ROOT} is not a valid git work tree."

  if [[ "${ALLOW_UNCOMMITTED:-false}" != "true" ]]; then
    if ! git -C "${REPO_ROOT}" diff --quiet --ignore-submodules --exit-code; then
      git -C "${REPO_ROOT}" status --short >&2 || true
      die "Repository is dirty; refusing to create a release tag."
    fi
  fi
}

generate_ephemeral_keys() {
  printf 'INFO: Generating throwaway build signing keys via signing-key-create...\n'
  "${REPO_ROOT}/help-steps/signing-key-create"
}

configure_git_signing() {
  git -C "${REPO_ROOT}" config user.name "${DEBFULLNAME}"
  git -C "${REPO_ROOT}" config user.email "${DEBEMAIL}"
  git -C "${REPO_ROOT}" config gpg.format "openpgp"
  git -C "${REPO_ROOT}" config gpg.openpgp.program "${REPO_ROOT}/help-steps/sq-git-wrapper"
  git -C "${REPO_ROOT}" config user.signingkey "${DEBEMAIL}"
  git -C "${REPO_ROOT}" config commit.gpgsign true
  git -C "${REPO_ROOT}" config tag.gpgSign true
}

sign_and_verify_release_tag() {
  local existing_tag head_commit

  # Ensure RELEASE_TAG is the sole tag pointing at HEAD so git_sanity_test passes
  while IFS= read -r existing_tag; do
    [[ -z "${existing_tag}" || "${existing_tag}" == "${RELEASE_TAG}" ]] && continue
    printf "INFO: Removing extra local tag '%s' at HEAD.\n" "${existing_tag}"
    git -C "${REPO_ROOT}" tag -d "${existing_tag}" >/dev/null
  done < <(git -C "${REPO_ROOT}" for-each-ref --points-at=HEAD --format='%(refname:strip=2)' refs/tags)

  head_commit="$(git -C "${REPO_ROOT}" rev-parse HEAD)"
  printf "INFO: Signing tag '%s' onto HEAD (%s)\n" "${RELEASE_TAG}" "${head_commit}"
  git -C "${REPO_ROOT}" tag -s -f -m "${BUILD_MODE}: ${RELEASE_TAG}" "${RELEASE_TAG}" HEAD
  git -C "${REPO_ROOT}" tag -v "${RELEASE_TAG}"
}

verify_signing_toolchain() {
  if [[ -x "${REPO_ROOT}/help-steps/signing-key-test" ]]; then
    printf 'INFO: Running signing-key-test...\n'
    "${REPO_ROOT}/help-steps/signing-key-test"
  fi
}

main() {
  mkdir -p -- "${SIGNIFY_DIR}" "${SSH_DIR}"
  chmod 700 -- "${SIGNIFY_DIR}" "${SSH_DIR}"

  cd -- "${REPO_ROOT}"
  validate_repository
  generate_ephemeral_keys

  if [[ "${BUILD_MODE:-}" == "cache" ]]; then
    printf 'INFO: Cache mode detected; skipping tag signing and signing-key-test.\n'
    exit 0
  fi

  configure_git_signing
  sign_and_verify_release_tag
  verify_signing_toolchain

  printf 'INFO: Signing setup complete.\n'
}

main "$@"

