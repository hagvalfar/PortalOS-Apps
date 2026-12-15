#!/usr/bin/env bash
ID=syncthing VERSION=2.2.0
source "$(dirname "$0")/../common.sh"
stage
tgz="$(fetch "$(pick \
  https://github.com/syncthing/syncthing/releases/download/v2.2.0/syncthing-linux-arm64-v2.2.0.tar.gz \
  https://github.com/syncthing/syncthing/releases/download/v2.2.0/syncthing-linux-amd64-v2.2.0.tar.gz)" \
  "$(pick b318c3e4952685cc339587a5039a704e5f6c74fe39dd734b5623306f83ae4a36 \
          7482a95771c7ac7adf1b59dd1c471ca11ab54387c35557a209d09a7b363dcda4)" "syncthing-${ARCH}.tar.gz")"
dir="syncthing-linux-$(pick arm64 amd64)-v2.2.0"
tar -xzOf "${tgz}" "${dir}/syncthing" > "${STAGE}/bin/syncthing"
tar -xzOf "${tgz}" "${dir}/LICENSE.txt" > "${STAGE}/licenses/syncthing-MPL-2.0.txt"
chmod +x "${STAGE}/bin/syncthing"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "SYNC" "#1f8fd6" "#0a4c8a"
finish
