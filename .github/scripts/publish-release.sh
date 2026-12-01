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

: "${BUILD_MODE:?BUILD_MODE is required}"
: "${BUILD_VERSION:?BUILD_VERSION is required}"
: "${RELEASE_TAG:?RELEASE_TAG is required}"
: "${GITHUB_SHA:?GITHUB_SHA is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
: "${CI_PRIVATE_KEY:?CI_PRIVATE_KEY is required}"
: "${GH_TOKEN:?GH_TOKEN is required}"

if [[ "${BUILD_MODE}" != "nightly" && "${BUILD_MODE}" != "release" ]]; then
  echo "ERROR: Unsupported BUILD_MODE: ${BUILD_MODE}" >&2
  exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="${GITHUB_WORKSPACE:-$(pwd)}"
ARTIFACT_ROOT="${WORKSPACE}/release-artifacts"
MERGED_DIR="${WORKSPACE}/release-merged"
NOTES_DIR="${WORKSPACE}/release-notes-parts"
RENDERER="${SCRIPT_DIR}/render-notes.py"
GIT_URL="${GIT_URL:-${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY}}"
RUN_ID="${GITHUB_RUN_ID:-local}"
NOTES_FILE="${RUNNER_TEMP:-/tmp}/release-notes-${RUN_ID}.md"
GNUPGHOME="$(mktemp -d)"

# Unique tag used exclusively while the release is an unpublished draft
STAGING_PREFIX="staging-${RELEASE_TAG}-"
STAGING_TAG="${STAGING_PREFIX}${RUN_ID}-$$"
DRAFT_ID=""
TAG_CREATED=false
PUBLISH_SUCCEEDED=false

export GNUPGHOME
chmod 700 "${GNUPGHOME}"

should_skip_matrix_file() {
  local filename="${1##*/}"

  case "${filename}" in
    derivative.asc|\
    kicksecure-developer-patrick.asc|\
    mullvad-keyring.asc|\
    oracle_vbox_2016.asc|\
    tbb-team.asc|\
    torprojectarchive.asc)
      return 0
      ;;
  esac

  [[ "${filename}" =~ ^[[:xdigit:]]{40}\.asc$ ]]
}

rollback_publication() {
  echo "ERROR: Publication failed; attempting cleanup." >&2

  if [[ -n "${DRAFT_ID}" && "${DRAFT_ID}" != "null" ]]; then
    gh api --method DELETE "repos/${GITHUB_REPOSITORY}/releases/${DRAFT_ID}" >/dev/null 2>&1 || true
  fi

  if [[ "${BUILD_MODE}" == "release" && "${TAG_CREATED}" == "true" ]]; then
    git push origin --delete "refs/tags/${RELEASE_TAG}" >/dev/null 2>&1 || true
  fi
}

cleanup_on_exit() {
  local status=$?
  trap - EXIT

  if ((status != 0)) && [[ "${PUBLISH_SUCCEEDED}" != "true" ]]; then
    rollback_publication || true
  fi

  rm -rf -- "${GNUPGHOME}" || true
  return "${status}"
}
trap cleanup_on_exit EXIT

merge_matrix_artifacts() {
  if [[ ! -d "${ARTIFACT_ROOT}" ]]; then
    echo "ERROR: Downloaded matrix artifacts not found: ${ARTIFACT_ROOT}" >&2
    exit 1
  fi

  rm -rf -- "${MERGED_DIR}" "${NOTES_DIR}"
  mkdir -p -- "${MERGED_DIR}" "${NOTES_DIR}"

  echo "=== Merge matrix artifacts ==="
  mapfile -d '' -t INPUT_FILES < <(
    find "${ARTIFACT_ROOT}" -type f -print0 | sort -z
  )

  if ((${#INPUT_FILES[@]} == 0)); then
    echo "ERROR: No files were downloaded from matrix artifacts." >&2
    exit 1
  fi

  for source in "${INPUT_FILES[@]}"; do
    filename="$(basename -- "${source}")"

    if should_skip_matrix_file "${filename}"; then
      echo "Skipping build-support file: ${filename}"
      continue
    fi

    if [[ "${filename}" == *-release-notes.md ]]; then
      destination="${NOTES_DIR}/${filename}"
    else
      destination="${MERGED_DIR}/${filename}"
    fi

    if [[ -e "${destination}" ]]; then
      if ! cmp -s -- "${source}" "${destination}"; then
        echo "ERROR: Matrix artifacts contain conflicting files named '${filename}'." >&2
        exit 1
      fi
      echo "Deduplicated identical shared asset: ${filename}"
      continue
    fi

    cp -- "${source}" "${destination}"
  done
}

compose_release_notes() {
  if [[ ! -f "${RENDERER}" ]]; then
    echo "ERROR: Release display renderer not found: ${RENDERER}" >&2
    exit 1
  fi

  mapfile -d '' -t NOTE_FILES < <(
    find "${NOTES_DIR}" -maxdepth 1 -type f \
      -name '*-release-notes.md' -print0 | sort -z
  )

  if ((${#NOTE_FILES[@]} == 0)); then
    echo "ERROR: No per-build release notes were found." >&2
    exit 1
  fi

  printf '### 🛠️ Build Manifest\n\n' > "${NOTES_FILE}"

  for note_file in "${NOTE_FILES[@]}"; do
    cat -- "${note_file}" >> "${NOTES_FILE}"
    printf '\n' >> "${NOTES_FILE}"
  done

  printf -- '---\n\n' >> "${NOTES_FILE}"
  echo "=== Render unified flavor menu and SHA-512 summary ==="
  python3 "${RENDERER}" \
    "${MERGED_DIR}" \
    "${GIT_URL}" \
    "${RELEASE_TAG}" \
    >> "${NOTES_FILE}"
}

collect_staged_assets() {
  mapfile -d '' -t STAGED_ASSETS < <(
    find "${MERGED_DIR}" -maxdepth 1 -type f \
      -print0 | sort -z
  )

  if ((${#STAGED_ASSETS[@]} == 0)); then
    echo "ERROR: No merged assets to publish." >&2
    exit 1
  fi
}

import_signing_key() {
  echo "=== Import signing key and configure Git ==="
  printf '%s' "${CI_PRIVATE_KEY}" | gpg --batch --import

  local fingerprint
  fingerprint="$(
    gpg --batch --with-colons --list-secret-keys |
      awk -F: '$1 == "fpr" { print $10; exit }'
  )"

  if [[ -z "${fingerprint}" ]]; then
    echo "ERROR: No GPG secret key found in CI_PRIVATE_KEY." >&2
    exit 1
  fi

  git config user.name "${DEBFULLNAME:-tabletseeker-ci}"
  git config user.email "${DEBEMAIL:-tabletseeker-ci@github.com}"
  git config user.signingkey "${fingerprint}"
}

cleanup_stale_drafts() {
  echo "=== Sweep any orphaned staging drafts ==="
  local stale_id

  while IFS= read -r stale_id; do
    [[ -z "${stale_id}" ]] && continue
    echo "Deleting orphaned draft release: ${stale_id}"
    gh api --method DELETE "repos/${GITHUB_REPOSITORY}/releases/${stale_id}" >/dev/null || true
  done < <(
    gh api "repos/${GITHUB_REPOSITORY}/releases?per_page=30" |
      jq -r --arg prefix "${STAGING_PREFIX}" --arg tag "${RELEASE_TAG}" \
        '.[] | select(.draft == true and (.tag_name == "" or .tag_name == $tag or (.tag_name | startswith($prefix)))) | .id'
  )
}

sign_and_push_tag() {
  local message="$1"
  local -a tag_args=(-s "${RELEASE_TAG}" "${GITHUB_SHA}" -m "${message}")
  local -a push_args=(origin "refs/tags/${RELEASE_TAG}")

  if [[ "${BUILD_MODE}" == "nightly" ]]; then
    tag_args=(-f "${tag_args[@]}")
    push_args=(--force "${push_args[@]}")
  fi

  echo "=== Sign and push release tag: ${RELEASE_TAG} ==="
  git tag "${tag_args[@]}"
  git verify-tag "${RELEASE_TAG}"
  git push "${push_args[@]}"
  TAG_CREATED=true
}

create_draft_and_upload_assets() {
  local title="$1"

  echo "=== Create draft release and upload assets in parallel ==="
  DRAFT_ID="$(
    gh api \
      --method POST \
      "repos/${GITHUB_REPOSITORY}/releases" \
      -f tag_name="${STAGING_TAG}" \
      -f target_commitish="${GITHUB_SHA}" \
      -f name="${title}" \
      -F body=@"${NOTES_FILE}" \
      -F draft=true \
      -F prerelease=false \
      --jq '.id'
  )"

  if [[ -z "${DRAFT_ID}" || "${DRAFT_ID}" == "null" ]]; then
    echo "ERROR: Failed to create draft release." >&2
    exit 1
  fi

  gh release upload "${STAGING_TAG}" \
    --repo "${GITHUB_REPOSITORY}" \
    --clobber \
    -- "${STAGED_ASSETS[@]}"
}

delete_existing_nightly_releases() {
  echo "=== Delete previous nightly release(s) for ${RELEASE_TAG} ==="
  local existing_id

  # Direct tag lookup (bypasses pagination/caching)
  existing_id="$(
    gh api "repos/${GITHUB_REPOSITORY}/releases/tags/${RELEASE_TAG}" \
      --jq '.id' 2>/dev/null || true
  )"
  if [[ -n "${existing_id}" && "${existing_id}" != "null" && "${existing_id}" != "${DRAFT_ID}" ]]; then
    echo "Deleting previous nightly release (by tag): ${existing_id}"
    gh api --method DELETE "repos/${GITHUB_REPOSITORY}/releases/${existing_id}" >/dev/null
  fi

  # Sweep any remaining published releases matching the tag
  while IFS= read -r existing_id; do
    [[ -z "${existing_id}" || "${existing_id}" == "${DRAFT_ID}" ]] && continue
    echo "Deleting previous nightly release (by list): ${existing_id}"
    gh api --method DELETE "repos/${GITHUB_REPOSITORY}/releases/${existing_id}" >/dev/null || true
  done < <(
    gh api "repos/${GITHUB_REPOSITORY}/releases?per_page=30" |
      jq -r --arg tag "${RELEASE_TAG}" \
        '.[] | select(.draft == false and .tag_name == $tag) | .id'
  )
}

promote_draft_release() {
  echo "=== Promote draft release ${DRAFT_ID} to ${RELEASE_TAG} ==="
  gh api \
    --method PATCH \
    "repos/${GITHUB_REPOSITORY}/releases/${DRAFT_ID}" \
    -f tag_name="${RELEASE_TAG}" \
    -f target_commitish="${GITHUB_SHA}" \
    -F draft=false \
    -F prerelease=false \
    -f make_latest="true" >/dev/null

  DRAFT_ID=""
}

main() {
  local title tag_message

  merge_matrix_artifacts
  compose_release_notes
  collect_staged_assets
  import_signing_key

  if [[ "${BUILD_MODE}" == "nightly" ]]; then
    title="${RELEASE_TITLE:-Nightly Build:} ${BUILD_VERSION}"
    tag_message="Nightly ${BUILD_VERSION}"
  else
    echo "=== Verify tag and release do not already exist ==="
    if git ls-remote --exit-code --tags origin "refs/tags/${RELEASE_TAG}" >/dev/null 2>&1; then
      echo "ERROR: Release tag already exists: ${RELEASE_TAG}" >&2
      exit 1
    fi
    if gh release view "${RELEASE_TAG}" >/dev/null 2>&1; then
      echo "ERROR: A release already exists for ${RELEASE_TAG}." >&2
      exit 1
    fi
    title="${RELEASE_TITLE:-Production Release:} ${BUILD_VERSION}"
    tag_message="Release ${RELEASE_TAG}"
  fi

  cleanup_stale_drafts
  create_draft_and_upload_assets "${title}"
  sign_and_push_tag "${tag_message}"

  if [[ "${BUILD_MODE}" == "nightly" ]]; then
    delete_existing_nightly_releases
  fi

  promote_draft_release

  PUBLISH_SUCCEEDED=true
  echo "=== Publication completed: ${RELEASE_TAG} ==="
}

main "$@"

