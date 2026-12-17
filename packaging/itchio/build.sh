#!/usr/bin/env bash
# itch.io 1.1.1: the upstream NextUI pak, unchanged, plus the PortalOS
# manifest and portal-launch.sh. aarch64 only.
ID=itchio VERSION=1.1.1.1  # 1.1.1 + PortalOS revision 1: TG5040 detection
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "itchio: aarch64 only" >&2; exit 0; }
stage
zip="$(fetch https://github.com/carroarmato0/NextUI-Itchio-Pak/releases/download/v1.1.1/Itch-io.pak.zip \
  88d4af00541e96a64b7bca6f9e35fc07b1189b3386bf05e93843c51e6a713358 itchio-pak.zip)"
unzip -q -o "${zip}" -d "${STAGE}"
lic="$(fetch https://raw.githubusercontent.com/carroarmato0/NextUI-Itchio-Pak/v1.1.1/LICENSE \
  "$(cat "$(dirname "$0")/LICENSE.sha256")" itchio-LICENSE)"
cp "${lic}" "${STAGE}/licenses/itchio-pak-MIT.txt"
rm -f "${STAGE}/LICENSE.sha256"

"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "itch" "#fa5c5c" "#b02a2a"
finish
