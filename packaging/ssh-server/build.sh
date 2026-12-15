#!/usr/bin/env bash
# Dropbear 2024.86 for aarch64 glibc, as built for the TrimUI Smart Pro S by
# josegonzalez/minui-dropbear-server-pak (MIT). Device only: no x86_64 build.
ID=ssh-server VERSION=2024.86
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "ssh-server: aarch64 only" >&2; exit 0; }
stage
zip="$(fetch https://github.com/josegonzalez/minui-dropbear-server-pak/releases/download/0.9.0/SSH.Server.pak.zip \
  e7e3a91369c682d142df0d139fb60badeea2bbb52bd6297defe118f1c6ca4c8b ssh-pak.zip)"
unzip -p "${zip}" bin/arm64/dropbear > "${STAGE}/bin/dropbear"
unzip -p "${zip}" LICENSE > "${STAGE}/licenses/minui-dropbear-server-pak-MIT.txt"
chmod +x "${STAGE}/bin/dropbear"
lic="$(fetch https://raw.githubusercontent.com/mkj/dropbear/DROPBEAR_2024.86/LICENSE \
  "$(cat "$(dirname "$0")/LICENSE.sha256")" dropbear-LICENSE)"
cp "${lic}" "${STAGE}/licenses/dropbear-MIT.txt"
rm -f "${STAGE}/LICENSE.sha256"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "SSH" "#3a3f58" "#15182a"
finish
