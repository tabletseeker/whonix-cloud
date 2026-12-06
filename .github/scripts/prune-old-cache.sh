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

if (( $# != 1 )) || [[ -z "${1}" ]]; then
  printf 'Usage: %s <KEY_REGEX>\n' "${0##*/}" >&2
  exit 2
fi

: "${GH_TOKEN:?GH_TOKEN is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
: "${GITHUB_REF:?GITHUB_REF is required}"

prune_regex="$1"
export prune_regex

gh cache list \
  --repo "${GITHUB_REPOSITORY}" \
  --ref "${GITHUB_REF}" \
  --sort created_at \
  --order desc \
  --limit 500 \
  --json id,key,createdAt \
  --jq '[.[] | select(.key | test(env.prune_regex))] | sort_by(.createdAt) | .[:-1] | .[].id' | \
  xargs -r -t -n 1 gh cache delete --repo "${GITHUB_REPOSITORY}"

