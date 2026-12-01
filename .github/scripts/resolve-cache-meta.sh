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

: "${FRESHNESS:?FRESHNESS is required}"
: "${ARCH:?ARCH is required}"
: "${RUN_ID:?RUN_ID is required}"
: "${ARTIFACT_ID:?ARTIFACT_ID is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

if [[ ! "${ARCH}" =~ ^[a-z0-9_-]+$ ]]; then
  echo "ERROR: Invalid ARCH: ${ARCH}" >&2
  exit 1
fi

case "${FRESHNESS}" in
  frozen)
    : "${SNAP_HASH:?SNAP_HASH is required when FRESHNESS=frozen}"
    tier="frozen-${SNAP_HASH}"
    approx_prune_regex="^approx-trixie-frozen-[^-]+-${ARCH}-"
    oci_prune_regex="^oci-trixie-frozen-[^-]+-${ARCH}-"
    ;;
  current)
    tier="current-$(date -u +%G-W%V)"
    approx_prune_regex="^approx-trixie-current-[0-9]{4}-W[0-9]{2}-${ARCH}-"
    oci_prune_regex="^oci-trixie-current-[0-9]{4}-W[0-9]{2}-${ARCH}-"
    ;;
  *)
    echo "ERROR: Unsupported FRESHNESS: ${FRESHNESS}" >&2
    exit 1
    ;;
esac

approx_prefix="approx-trixie-${tier}-${ARCH}-"
approx_key="${approx_prefix}${RUN_ID}-${ARTIFACT_ID}"

cat <<EOF >> "${GITHUB_OUTPUT}"
tier=${tier}
approx_prefix=${approx_prefix}
approx_key=${approx_key}
approx_prune_regex=${approx_prune_regex}
oci_prune_regex=${oci_prune_regex}
EOF

cat <<EOF
Cache tier: ${tier}
Approx key: ${approx_key}
Approx prune regex: ${approx_prune_regex}
OCI prune regex: ${oci_prune_regex}
EOF

