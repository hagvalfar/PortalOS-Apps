#!/usr/bin/env bash
# Grout 5.4.1.0: the upstream NextUI pak, unchanged, plus the PortalOS
# manifest and portal-launch.sh. aarch64 only.
ID=grout VERSION=5.4.1.1  # 5.4.1.0 + PortalOS revision 1: TG5040 detection
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "grout: aarch64 only" >&2; exit 0; }
stage
zip="$(fetch https://github.com/rommapp/grout/releases/download/v5.4.1.0/Grout.pak.zip \
  97190709998ad5db87d90a439af900f79382e93f36737e1a6992eb3e95bc6bc0 grout-pak.zip)"
unzip -q -o "${zip}" -d "${STAGE}"
cp "${STAGE}/LICENSE" "${STAGE}/licenses/grout-MIT.txt"
mkdir -p "${STAGE}/bin" && mv "${STAGE}/grout" "${STAGE}/bin/grout" && sed -i 's|^\./grout|./bin/grout|' "${STAGE}/launch.sh"
grep -q "^./bin/grout" "${STAGE}/launch.sh"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "RomM" "#8a5cf5" "#4b25a8"
finish
