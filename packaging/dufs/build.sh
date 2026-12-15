#!/usr/bin/env bash
ID=dufs VERSION=0.47.0
source "$(dirname "$0")/../common.sh"
stage
tgz="$(fetch "$(pick \
  https://github.com/sigoden/dufs/releases/download/v0.47.0/dufs-v0.47.0-aarch64-unknown-linux-musl.tar.gz \
  https://github.com/sigoden/dufs/releases/download/v0.47.0/dufs-v0.47.0-x86_64-unknown-linux-musl.tar.gz)" \
  "$(pick faf1c961ad47c5d636b14956b6279e1278453517cd5d3c274d21d522b495800a \
          c715c44b195f6133ca0f47e6fdc8d6015ec64b7fd9ac8e1c578ca23a92206aa4)" "dufs-${ARCH}.tar.gz")"
tar -xzf "${tgz}" -C "${STAGE}/bin" dufs
lic="$(fetch https://raw.githubusercontent.com/sigoden/dufs/v0.47.0/LICENSE-MIT \
  "$(cat "$(dirname "$0")/LICENSE-MIT.sha256")" dufs-LICENSE-MIT)"
cp "${lic}" "${STAGE}/licenses/dufs-MIT.txt"
rm -f "${STAGE}/LICENSE-MIT.sha256"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "WEB" "#2f9e6e" "#11613f"
finish
