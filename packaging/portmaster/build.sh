#!/usr/bin/env bash
# PortMaster, TrimUI edition (PortsMaster/PortMaster-GUI release
# 2026.12.14-0830, MIT), bundled as is and unpacked on first start.
ID=portmaster VERSION=2026.12.15
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "portmaster: aarch64 only" >&2; exit 0; }
stage
zip="$(fetch https://github.com/PortsMaster/PortMaster-GUI/releases/download/2026.12.14-0830/trimui.portmaster.zip \
  16c0d29c2f08ff39f1d2e0ca01f5e5b3077c6e98f041c35a57af2f1c2072000b trimui.portmaster-2026.12.14-0830.zip)"
lic="$(fetch https://raw.githubusercontent.com/PortsMaster/PortMaster-GUI/2026.12.14-0830/LICENSE \
  ad472b77840ebffc06dae38a37ae6f65aea14401920cc9e168782bfd11d4f62b portmaster-LICENSE)"
cp "${zip}" "${STAGE}/trimui.portmaster.zip"
cp "${lic}" "${STAGE}/licenses/PortMaster-GUI-MIT.txt"
unzip -p "${zip}" Apps/PortMaster/icon.png >"${STAGE}/icon.png"
[[ -s "${STAGE}/icon.png" ]]
finish
