#!/usr/bin/env bash

## Copyright (C) 2026-2027 tabletseeker <tabletseeker-git@protonmail.com>
## See the LICENSE for conditions of reproduction or redistribution.
## All rights reserved by the repository maintainer

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

setup_pbuilder_vbox_hook() {
  sudo mkdir -p /etc/pbuilder/hooks
  sudo tee /etc/pbuilder/hooks/F50-vbox-runtime-dir >/dev/null <<'EOF'
#!/bin/sh
set -e
mkdir -p /run/user/101
chown 101:101 /run/user/101
chmod 0700 /run/user/101
if [ -f /usr/bin/dist-installer-cli-standalone ]; then
  sed -i 's/\[ "\${BASH_SOURCE\[0\]}" = "\${0}" \] && \[ "\${#}" -ge 1 \]/[ "${BASH_SOURCE[0]}" = "${0}" ] \&\& [ -z "${LOCK_NAME-}" ] \&\& [ "${#}" -ge 1 ]/' /usr/bin/dist-installer-cli-standalone
fi
EOF
  sudo chmod 0755 /etc/pbuilder/hooks/F50-vbox-runtime-dir
  printf 'HOOKDIR="/etc/pbuilder/hooks"\n' | sudo tee /root/.pbuilderrc >/dev/null
}

setup_pbuilder_vbox_hook
"${SCRIPT_DIR}/ci-signing-setup.sh"
"${SCRIPT_DIR}/seed-backport-packages.sh"

