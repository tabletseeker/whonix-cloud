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
readonly VM_HELPER="${SCRIPT_DIR}/vm-sync-helper.sh"
readonly WORKSPACE_DIR="${GITHUB_WORKSPACE:-$(pwd)}"
readonly REQUIRED_CMDS=(ssh-keygen cloud-localds qemu-img qemu-system-x86_64)

tail_pid=""

stop_tail() {
  if [[ -n "${tail_pid}" ]]; then
    kill "${tail_pid}" 2>/dev/null || true
    tail_pid=""
  fi
}

require_commands() {
  local cmd
  for cmd in "$@"; do
    command -v "${cmd}" >/dev/null 2>&1 || {
      printf 'ERROR: Required command %s not found.\n' "${cmd}" >&2
      exit 1
    }
  done
}

main() {
  local pub_key

  require_commands "${REQUIRED_CMDS[@]}"

  echo "== Generating an ephemeral SSH keypair on the host runner =="
  rm -f -- "${WORKSPACE_DIR}/id_ed25519" "${WORKSPACE_DIR}/id_ed25519.pub"
  ssh-keygen -t ed25519 -N "" -f "${WORKSPACE_DIR}/id_ed25519"

  pub_key="$(< "${WORKSPACE_DIR}/id_ed25519.pub")"

  cat > "${WORKSPACE_DIR}/user-data" <<EOF
#cloud-config
users:
  - name: debian
    shell: /bin/bash
    ssh_authorized_keys:
      - ${pub_key}
    sudo: ALL=(ALL) NOPASSWD:ALL
EOF

  : > "${WORKSPACE_DIR}/meta-data"
  : > "${WORKSPACE_DIR}/vm_output.log"
  cloud-localds "${WORKSPACE_DIR}/cloud-init.img" "${WORKSPACE_DIR}/user-data" "${WORKSPACE_DIR}/meta-data"

  # Create copy-on-write overlay to enable caching of base debian-base.qcow2
  rm -f -- "${WORKSPACE_DIR}/build-work.qcow2"
  qemu-img create -f qcow2 -F qcow2 -b "${WORKSPACE_DIR}/debian-base.qcow2" "${WORKSPACE_DIR}/build-work.qcow2"

  echo "== Launching hardware-accelerated QEMU instance =="
  sudo qemu-system-x86_64 \
    -enable-kvm \
    -m 8G \
    -smp 4 \
    -cpu host \
    -pidfile "${WORKSPACE_DIR}/qemu.pid" \
    -drive "file=${WORKSPACE_DIR}/build-work.qcow2,format=qcow2,if=virtio" \
    -drive "file=${WORKSPACE_DIR}/cloud-init.img,format=raw,if=virtio,id=cloud" \
    -boot order=c \
    -nographic \
    -netdev user,id=n0,hostfwd=tcp::2222-:22 \
    -device virtio-net-pci,netdev=n0 \
    -serial "file:${WORKSPACE_DIR}/vm_output.log" &

  echo "== Streaming Guest OS /dev/ttyS0 =="
  tail -f "${WORKSPACE_DIR}/vm_output.log" > >(sed 's/^/[VM LOG] /') &
  tail_pid=$!
  trap stop_tail EXIT

  echo "== Waiting for guest OS initialization =="
  until "${VM_HELPER}" exec true >/dev/null 2>&1; do
    sleep 2
  done

  # Wait for actual cloud-init pass
  "${VM_HELPER}" exec cloud-init status --wait >/dev/null || true

  echo "== VM Boot completed successfully. Ending tty stream. =="
  stop_tail
  trap - EXIT

  # Provision container toolchain before restoring caches or running builds
  "${VM_HELPER}" exec bash -s < "${SCRIPT_DIR}/vm-provision.sh"
}

main "$@"

