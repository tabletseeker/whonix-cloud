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
export LC_ALL=C

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
readonly HELP_STEPS_DIR="${REPO_ROOT}/help-steps"

readonly TRACKER_URLS=(
  "http://fosstorrents.com:6969/announce"
  "udp://fosstorrents.com:6969/announce"
  "udp://tracker.opentrackr.org:1337/announce"
  "udp://tracker.torrent.eu.org:451"
)

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

join_by() {
  local delimiter="$1"
  shift
  local first="${1:-}"
  shift || true
  printf '%s' "${first}" "${@/#/${delimiter}}"
}

is_standalone_whonix_flavor() {
  local -a flavors=()
  read -r -a flavors <<< "${flavors_list:-}"
  (( ${#flavors[@]} == 1 )) && [[ "${flavors[0]}" == whonix-gateway-* || "${flavors[0]}" == whonix-workstation-* ]]
}

has_qcow2_target() {
  local target
  for target in ${dist_build_multi_target_list:-qcow2}; do
    [[ "${target}" == "qcow2" ]] && return 0
  done
  return 1
}

copy_legal_files() {
  local src_dir="${source_code_folder_dist}/packages/whonix/whonix-base-files/usr/share/whonix"
  cp -- "${src_dir}/WHONIX_BINARY_LICENSE_AGREEMENT" "${dist_binary_build_folder}/WHONIX_BINARY_LICENSE_AGREEMENT"
  cp -- "${src_dir}/WHONIX_DISCLAIMER" "${dist_binary_build_folder}/WHONIX_DISCLAIMER"
}

compress_libvirt_archive() {
  local archive_basename="$1"
  local archive_path="$2"
  local qcow2_basename
  qcow2_basename="$(basename -- "${binary_image_qcow2_file}")"

  local -a archive_members=(
    "WHONIX_BINARY_LICENSE_AGREEMENT"
    "WHONIX_DISCLAIMER"
    "${SHORT_VMNAME}.xml"
    "${qcow2_basename}"
  )

  test -f "${dist_binary_build_folder}/${SHORT_VMNAME}.xml"
  safe-rm --force -- "${archive_basename}"

  local total_size
  total_size="$(du --apparent-size --bytes --total "${archive_members[@]}" | awk 'END {print $1}')"

  tar \
    --create \
    --owner=0 --group=0 --numeric-owner \
    --mode=go=rX,u+rw,a-s \
    --sort=name \
    --sparse \
    --exclude='.git' \
    --mtime="@${SOURCE_DATE_EPOCH}" \
    --directory="${dist_binary_build_folder}" \
    --file - \
    "${archive_members[@]}" \
    | pv --force --interval 5 --size="${total_size}" \
    | xz \
    > "${archive_basename}"

  strip-nondeterminism "${archive_basename}"
  sync
  test -r "${archive_path}"

  safe-rm --force -- \
    "${binary_image_qcow2_file}" \
    "${dist_binary_build_folder}/${SHORT_VMNAME}.xml" \
    "${dist_binary_build_folder}/WHONIX_BINARY_LICENSE_AGREEMENT" \
    "${dist_binary_build_folder}/WHONIX_DISCLAIMER"
}

generate_release_metadata() {
  local archive_basename="$1"
  local archive_path="$2"
  local trackers
  trackers="$(join_by ',' "${TRACKER_URLS[@]}")"

  safe-rm --force -- "${archive_basename}.torrent"
  mktorrent \
    --verbose \
    --announce="${trackers}" \
    --web-seed "https://download.${project_clearnet}/libvirt/${dist_build_version}/${archive_basename}" \
    -o "${archive_basename}.torrent" \
    "${archive_basename}"
  transmission-show "${archive_basename}.torrent"

  sha512sum -- "${archive_basename}" > "${archive_basename}.sha512sums"
  sha512sum --check -- "${archive_basename}.sha512sums"

  "${dist_developer_meta_files_folder}/usr/bin/dm-reproducible-buildinfo" \
    --target "qcow2" \
    --image "${archive_path}"

  if [[ -f "${binary_image_raw_file}.cdx.json" ]]; then
    safe-rm --force -- "${archive_basename}.cdx.json"
    cp -- "${binary_image_raw_file}.cdx.json" "${archive_basename}.cdx.json"
    safe-rm --force -- "${binary_image_raw_file}.cdx.json"
  fi
}

main() {
  [[ "${BUILD_MODE:-}" == "cache" ]] && exit 0
  is_standalone_whonix_flavor || exit 0
  has_qcow2_target || exit 0

  cd -- "${HELP_STEPS_DIR}"

  unset CI SKIP_SCRIPTS
  source pre
  source variables

  if [[ "${dist_build_qcow2:-}" != "true" ]] || [[ "${dist_build_type_short:-}" != "whonix" ]]; then
    exit 0
  fi

  local archive_basename="${SHORT_VMNAME}-${dist_build_desktop}-${dist_build_version}.${target_architecture_pretty_name}.qcow2.libvirt.xz"
  local archive_path="${dist_binary_build_folder}/${archive_basename}"

  if [[ -f "${archive_path}" ]]; then
    printf 'INFO: Standalone VM archive already exists: %s\n' "${archive_path}"
    exit 0
  fi

  [[ -f "${binary_image_qcow2_file}" ]] || die "Expected uncompressed QCOW2 not found: ${binary_image_qcow2_file}"
  [[ -n "${SOURCE_DATE_EPOCH:-}" ]] || die "SOURCE_DATE_EPOCH is unset; refusing non-reproducible archive."

  cd -- "${dist_binary_build_folder}"

  printf '=== Packaging standalone %s QCOW2 archive ===\n' "${SHORT_VMNAME}"
  copy_legal_files
  compress_libvirt_archive "${archive_basename}" "${archive_path}"
  generate_release_metadata "${archive_basename}" "${archive_path}"
  sync
  printf '=== Standalone %s packaging complete: %s ===\n' "${SHORT_VMNAME}" "${archive_basename}"
}

main "$@"

