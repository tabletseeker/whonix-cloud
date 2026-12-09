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

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

prune_caches() {
  local prune_regex="$1"
  local entries deleted_count=0
  local cache_id cache_key created_at

  entries="$(
    gh cache list \
      --repo "${GITHUB_REPOSITORY}" \
      --ref "${GITHUB_REF}" \
      --sort created_at \
      --order desc \
      --limit 500 \
      --json id,key,createdAt \
      --jq --arg re "${prune_regex}" \
        '[.[] | select(.key | test($re))] | sort_by(.createdAt) | .[:-1] | .[] | "\(.id)\t\(.key)\t\(.createdAt)"'
  )"

  if [[ -z "${entries}" ]]; then
    printf 'INFO: No superseded caches matched regex: %s\n' "${prune_regex}"
    return 0
  fi

  while IFS=$'\t' read -r cache_id cache_key created_at; do
    [[ -n "${cache_id}" ]] || continue
    printf 'INFO: Deleting superseded cache: key=%s created_at=%s id=%s\n' \
      "${cache_key}" "${created_at}" "${cache_id}"
    gh cache delete "${cache_id}" --repo "${GITHUB_REPOSITORY}"
    deleted_count=$(( deleted_count + 1 ))
  done <<< "${entries}"

  printf 'INFO: Pruned %d superseded cache(s).\n' "${deleted_count}"
}

main() {
  if (( $# != 1 )) || [[ -z "${1}" ]]; then
    printf 'Usage: %s <KEY_REGEX>\n' "${0##*/}" >&2
    exit 2
  fi

  [[ -n "${GH_TOKEN:-}" ]] || die "GH_TOKEN is required."
  [[ -n "${GITHUB_REPOSITORY:-}" ]] || die "GITHUB_REPOSITORY is required."
  [[ -n "${GITHUB_REF:-}" ]] || die "GITHUB_REF is required."

  prune_caches "$1"
}

main "$@"

