#!/usr/bin/env bash
ID=filebrowser VERSION=2.63.23
source "$(dirname "$0")/../common.sh"
stage
tgz="$(fetch "$(pick \
  https://github.com/filebrowser/filebrowser/releases/download/v2.63.23/linux-arm64-filebrowser.tar.gz \
  https://github.com/filebrowser/filebrowser/releases/download/v2.63.23/linux-amd64-filebrowser.tar.gz)" \
  "$(pick c55b3450b6ac07ef73b5b49f0b2955a8e755100b71af1df73f9e5d25b12fd27a \
          b14db2bb8033caa3f80205eb6578b2ed0744ebd9e716b790bc4a9703ce909e88)" "filebrowser-${ARCH}.tar.gz")"
tar -xzf "${tgz}" -C "${STAGE}/bin" filebrowser
tar -xzOf "${tgz}" LICENSE > "${STAGE}/licenses/filebrowser-Apache-2.0.txt"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "FILES" "#e0a028" "#a5650c"
finish
