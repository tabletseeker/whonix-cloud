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
: "${CI_SIGNIFY_PUBLIC_KEY:?CI_SIGNIFY_PUBLIC_KEY is required}"
: "${CI_SIGNIFY_PRIVATE_KEY:?CI_SIGNIFY_PRIVATE_KEY is required}"
: "${GH_TOKEN:?GH_TOKEN is required}"

if [[ "${BUILD_MODE}" != "nightly" && "${BUILD_MODE}" != "release" ]]; then
  echo "ERROR: Unsupported BUILD_MODE: ${BUILD_MODE}" >&2
  exit 1
fi

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly WORKSPACE="${GITHUB_WORKSPACE:-$(pwd)}"
readonly ARTIFACT_ROOT="${WORKSPACE}/release-artifacts"
readonly MERGED_DIR="${WORKSPACE}/release-merged"
readonly NOTES_DIR="${WORKSPACE}/release-notes-parts"
readonly RENDERER="${SCRIPT_DIR}/render-notes.py"
readonly GIT_URL="${GIT_URL:-${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY}}"
readonly RUN_ID="${GITHUB_RUN_ID:-local}"
readonly NOTES_FILE="${RUNNER_TEMP:-/tmp}/release-notes-${RUN_ID}.md"

readonly SIGNER_NAME="${DEBFULLNAME:-tabletseeker-ci}"
readonly SIGNER_EMAIL="${DEBEMAIL:-tabletseeker-ci@github.com}"

readonly KEYRING_TMP="$(mktemp -d)"
readonly GNUPGHOME="${KEYRING_TMP}/gnupg"
readonly SEQUOIA_HOME="${KEYRING_TMP}/sequoia"
readonly SIGNIFY_DIR="${KEYRING_TMP}/signify"
readonly REASSEMBLE_DIR="${KEYRING_TMP}/reassemble"

mkdir -p -- "${GNUPGHOME}" "${SEQUOIA_HOME}" "${SIGNIFY_DIR}" "${REASSEMBLE_DIR}"
chmod 700 -- "${KEYRING_TMP}" "${GNUPGHOME}" "${SEQUOIA_HOME}" "${SIGNIFY_DIR}" "${REASSEMBLE_DIR}"

export GNUPGHOME SEQUOIA_HOME

readonly SIGNIFY_SEC="${SIGNIFY_DIR}/keyname.sec"
readonly SIGNIFY_PUB="${SIGNIFY_DIR}/keyname.pub"

# Unique tag used exclusively while the release is an unpublished draft
readonly STAGING_PREFIX="staging-${RELEASE_TAG}-"
readonly STAGING_TAG="${STAGING_PREFIX}${RUN_ID}-$$"
DRAFT_ID=""
TAG_CREATED=false
PUBLISH_SUCCEEDED=false

require_commands() {
  local cmd
  for cmd in "$@"; do
    command -v "${cmd}" >/dev/null 2>&1 || {
      echo "ERROR: Required command '${cmd}' not found." >&2
      exit 1
    }
  done
}

should_skip_matrix_file() {
  local filename="${1##*/}"

  # Discard all untrusted signatures and public keys from the build container;
  # real public keys and signatures are generated freshly during publish.
  case "${filename}" in
    *.asc|*.sig|*.pub)
      return 0
      ;;
  esac

  return 1
}

# Compare torrent payloads starting at the '4:info' dictionary so parallel
# jobs with differing 'creation date' headers deduplicate cleanly.
same_torrent_info() {
  local left="$1"
  local right="$2"
  local left_offset right_offset

  left_offset="$(LC_ALL=C grep -aob -m 1 '4:info' -- "${left}" | cut -d: -f1 || true)"
  right_offset="$(LC_ALL=C grep -aob -m 1 '4:info' -- "${right}" | cut -d: -f1 || true)"

  [[ "${left_offset}" =~ ^[0-9]+$ && "${right_offset}" =~ ^[0-9]+$ ]] || return 1

  cmp -s -- "${left}" "${right}" "${left_offset}" "${right_offset}"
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

  rm -rf -- "${KEYRING_TMP}" || true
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

  local source filename destination
  for source in "${INPUT_FILES[@]}"; do
    filename="$(basename -- "${source}")"

    if should_skip_matrix_file "${filename}"; then
      echo "Discarding untrusted build signature/key file: ${filename}"
      continue
    fi

    if [[ "${filename}" == *-release-notes.md ]]; then
      destination="${NOTES_DIR}/${filename}"
    else
      destination="${MERGED_DIR}/${filename}"
    fi

    if [[ -e "${destination}" ]]; then
      if cmp -s -- "${source}" "${destination}"; then
        echo "Deduplicated identical shared asset: ${filename}"
        continue
      fi

      if [[ "${filename}" == *.torrent ]] && same_torrent_info "${source}" "${destination}"; then
        echo "Deduplicated equivalent shared torrent (timestamp differs): ${filename}"
        continue
      fi

      echo "ERROR: Matrix artifacts contain conflicting files named '${filename}'." >&2
      exit 1
    fi

    cp -- "${source}" "${destination}"
  done
}

import_signing_keys() {
  echo "=== Import production OpenPGP & Signify keys ==="
  local key_tmp="${KEYRING_TMP}/ci-private-key.asc"
  printf '%s\n' "${CI_PRIVATE_KEY}" > "${key_tmp}"
  chmod 600 -- "${key_tmp}"

  # Import into Sequoia (sq) for artifact signing
  sq key import "${key_tmp}"
  sq cert import "${key_tmp}" || true

  # Import into GnuPG for Git tag signing
  gpg --batch --import "${key_tmp}"
  rm -f -- "${key_tmp}"

  local gpg_fpr
  gpg_fpr="$(
    gpg --batch --with-colons --list-secret-keys |
      awk -F: '$1 == "fpr" { print $10; exit }'
  )"

  if [[ -z "${gpg_fpr}" ]]; then
    echo "ERROR: Failed to resolve production OpenPGP key fingerprint." >&2
    exit 1
  fi

  # Link signer identity in Sequoia so --signer-email resolves cleanly
  sq pki link add --amount 120 --cert "${gpg_fpr}" --email "${SIGNER_EMAIL}" || true

  # Write Signify private and public keys
  printf '%s\n' "${CI_SIGNIFY_PRIVATE_KEY}" > "${SIGNIFY_SEC}"
  chmod 600 -- "${SIGNIFY_SEC}"
  printf '%s\n' "${CI_SIGNIFY_PUBLIC_KEY}" > "${SIGNIFY_PUB}"
  chmod 644 -- "${SIGNIFY_PUB}"

  # Configure Git to sign tags with the production OpenPGP key
  git config user.name "${SIGNER_NAME}"
  git config user.email "${SIGNER_EMAIL}"
  git config user.signingkey "${gpg_fpr}"

  # Export real public keys into MERGED_DIR for release publication
  sq cert export --cert "${gpg_fpr}" > "${MERGED_DIR}/whonix-developer-tabletseeker.asc"
  cp -- "${SIGNIFY_PUB}" "${MERGED_DIR}/whonix-cloud-signify.pub"
}

sign_single_file() {
  local target_path="$1"
  local display_name="$2"
  local out_dir="$3"

  local asc_file="${out_dir}/${display_name}.asc"
  local sig_file="${out_dir}/${display_name}.sig"

  rm -f -- "${asc_file}" "${sig_file}"

  # OpenPGP signature with file@name notation matching signing-lib.bsh
  sq sign \
    --signature-notation "file@name" "${display_name}" \
    --signer-email "${SIGNER_EMAIL}" \
    --signature-file="${asc_file}" \
    -- "${target_path}"

  sq verify \
    --signer-email "${SIGNER_EMAIL}" \
    --signature-file="${asc_file}" \
    -- "${target_path}" >/dev/null

  # Signify signature for files < 10 MB matching signing-lib.bsh
  local file_size_bytes file_size_mb
  file_size_bytes="$(stat -c '%s' "${target_path}")"
  file_size_mb=$(( file_size_bytes / 1024 / 1024 ))

  if (( file_size_mb < 10 )); then
    signify-openbsd -S -s "${SIGNIFY_SEC}" -m "${target_path}" -x "${sig_file}"
    signify-openbsd -V -p "${SIGNIFY_PUB}" -m "${target_path}" -x "${sig_file}" >/dev/null
  fi
}

sign_merged_artifacts() {
  echo "=== Verify checksums and sign release artifacts with production keys ==="
  local -a sha_files=()
  mapfile -d '' -t sha_files < <(
    find "${MERGED_DIR}" -maxdepth 1 -type f -name '*.sha512sums' -print0 | sort -z
  )

  if ((${#sha_files[@]} == 0)); then
    echo "ERROR: No .sha512sums files found to verify and sign." >&2
    exit 1
  fi

  declare -A signed_targets=()
  local sha_file sha_basename expected_line expected_hash target_name
  local target_to_sign temp_reassembled actual_hash

  for sha_file in "${sha_files[@]}"; do
    sha_basename="$(basename -- "${sha_file}")"
    expected_line="$(head -n 1 -- "${sha_file}")"
    expected_hash="${expected_line%% *}"
    target_name="${expected_line#*  }"

    if [[ -z "${expected_hash}" || -z "${target_name}" || "${target_name}" == "${expected_line}" ]]; then
      echo "ERROR: Malformed checksum file: ${sha_basename}" >&2
      exit 1
    fi

    target_to_sign=""
    temp_reassembled=""

    if [[ -f "${MERGED_DIR}/${target_name}" ]]; then
      target_to_sign="${MERGED_DIR}/${target_name}"
    else
      # Handle artifacts split into .part_* chunks by gather-artifacts.sh
      local -a parts=()
      mapfile -d '' -t parts < <(
        find "${MERGED_DIR}" -maxdepth 1 -type f -name "${target_name}.part_*" -print0 | sort -z
      )
      if ((${#parts[@]} == 0)); then
        echo "ERROR: Missing artifact (or split parts) referenced by ${sha_basename}: ${target_name}" >&2
        exit 1
      fi
      temp_reassembled="${REASSEMBLE_DIR}/${target_name}"
      cat -- "${parts[@]}" > "${temp_reassembled}"
      target_to_sign="${temp_reassembled}"
    fi

    # Verify artifact integrity against its .sha512sums before signing
    actual_hash="$(sha512sum -- "${target_to_sign}" | awk '{print $1}')"
    if [[ "${actual_hash}" != "${expected_hash}" ]]; then
      echo "ERROR: SHA-512 mismatch for ${target_name} (expected ${expected_hash}, got ${actual_hash})" >&2
      exit 1
    fi

    echo "Signing artifact: ${target_name}"
    sign_single_file "${target_to_sign}" "${target_name}" "${MERGED_DIR}"
    signed_targets["${target_name}"]=1

    if [[ -n "${temp_reassembled}" ]]; then
      rm -f -- "${temp_reassembled}"
    fi
  done

  # Sign all remaining files (.sha512sums, .torrent, .dm-buildinfo, VBoxGuestAdditions.iso, etc.)
  local -a extra_files=()
  mapfile -d '' -t extra_files < <(
    find "${MERGED_DIR}" -maxdepth 1 -type f -print0 | sort -z
  )

  local extra_file extra_name
  for extra_file in "${extra_files[@]}"; do
    extra_name="${extra_file##*/}"
    case "${extra_name}" in
      *.log|*.asc|*.sig|*.pub|*.part_*)
        continue
        ;;
    esac
    if [[ -z "${signed_targets["${extra_name}"]:-}" ]]; then
      echo "Signing file: ${extra_name}"
      sign_single_file "${extra_file}" "${extra_name}" "${MERGED_DIR}"
      signed_targets["${extra_name}"]=1
    fi
  done
}

compose_release_notes() {
  if [[ ! -f "${RENDERER}" ]]; then
    echo "ERROR: Release display renderer not found: ${RENDERER}" >&2
    exit 1
  fi

  if ! find "${NOTES_DIR}" -maxdepth 1 -type f -name '*-release-notes.md' -print -quit | grep -q .; then
    echo "ERROR: No per-build release notes were found." >&2
    exit 1
  fi

  echo "=== Render unified build manifest, flavor menu, and SHA-512 summary ==="
  python3 "${RENDERER}" \
    "${MERGED_DIR}" \
    "${GIT_URL}" \
    "${RELEASE_TAG}" \
    "${NOTES_DIR}" \
    > "${NOTES_FILE}"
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

upload_single_asset() {
  local file="$1"
  local name size
  name="$(basename -- "${file}")"
  size="$(numfmt --to=iec-i --suffix=B "$(stat -c '%s' -- "${file}")" 2>/dev/null || stat -c '%s bytes' -- "${file}")"

  echo "[Uploading] ${name} (${size})"
  gh release upload "${STAGING_TAG}" \
    --repo "${GITHUB_REPOSITORY}" \
    --clobber \
    -- "${file}" >/dev/null
  echo "[Completed] ${name}"
}

create_draft_and_upload_assets() {
  local title="$1"
  local total_assets="${#STAGED_ASSETS[@]}"
  local max_jobs=4

  echo "=== Create draft release and upload ${total_assets} assets in parallel ==="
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

  local file
  for file in "${STAGED_ASSETS[@]}"; do
    while (($(jobs -rp | wc -l) >= max_jobs)); do
      wait -n
    done
    upload_single_asset "${file}" &
  done

  while (($(jobs -rp | wc -l) > 0)); do
    wait -n
  done

  echo "=== All ${total_assets} assets uploaded successfully ==="
}

delete_existing_nightly_releases() {
  echo "=== Delete previous nightly release(s) for ${RELEASE_TAG} ==="
  local existing_id

  existing_id="$(
    gh api "repos/${GITHUB_REPOSITORY}/releases/tags/${RELEASE_TAG}" \
      --jq '.id' 2>/dev/null || true
  )"
  if [[ -n "${existing_id}" && "${existing_id}" != "null" && "${existing_id}" != "${DRAFT_ID}" ]]; then
    echo "Deleting previous nightly release (by tag): ${existing_id}"
    gh api --method DELETE "repos/${GITHUB_REPOSITORY}/releases/${existing_id}" >/dev/null
  fi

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
  require_commands gh git gpg jq python3 sha512sum signify-openbsd sq

  local title tag_message

  merge_matrix_artifacts
  import_signing_keys
  sign_merged_artifacts
  compose_release_notes
  collect_staged_assets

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
    title="${RELEASE_TITLE:-Production Build:} ${BUILD_VERSION}"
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

