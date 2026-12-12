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

: "${GH_TOKEN:?}"
: "${GITHUB_REPOSITORY:?}"
: "${GITHUB_REF:?}"

if (( $# != 1 )) || [[ -z "${1}" ]]; then
  printf 'Usage: %s <KEY_REGEX>\n' "${0##*/}" >&2
  exit 2
fi

readonly PRUNE_REGEX="$1"
readonly CACHE_LIMIT=500

prune_caches() {
  local raw_json kept_key entries
  local deleted_count=0
  local cache_id cache_key created_at

  raw_json="$(
    gh cache list \
      --repo "${GITHUB_REPOSITORY}" \
      --ref "${GITHUB_REF}" \
      --sort created_at \
      --order desc \
      --limit "${CACHE_LIMIT}" \
      --json id,key,createdAt \
      | jq -c --arg re "${PRUNE_REGEX}" \
        '[.[] | select(.key | test($re))] | sort_by(.createdAt)'
  )"

  kept_key="$(jq -r '.[-1].key // empty' <<< "${raw_json}")"
  entries="$(jq -r '.[:-1] | .[] | "\(.id)\t\(.key)\t\(.createdAt)"' <<< "${raw_json}")"

  if [[ -z "${entries}" ]]; then
    printf 'INFO: No superseded caches matched regex: %s (retained: %s)\n' \
      "${PRUNE_REGEX}" "${kept_key:-none}"
    return 0
  fi

  printf 'INFO: Retaining newest cache: %s\n' "${kept_key}"

  while IFS=$'\t' read -r cache_id cache_key created_at; do
    [[ -n "${cache_id}" ]] || continue
    printf 'INFO: Pruning superseded cache: key=%s created_at=%s id=%s\n' \
      "${cache_key}" "${created_at}" "${cache_id}"
    gh cache delete "${cache_id}" --repo "${GITHUB_REPOSITORY}"
    deleted_count=$(( deleted_count + 1 ))
  done <<< "${entries}"

  printf 'INFO: Pruned %d superseded cache(s).\n' "${deleted_count}"
}

main() {
  prune_caches
}

main "$@"


