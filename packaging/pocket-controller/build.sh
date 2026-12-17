#!/usr/bin/env bash
# Pocket Controller 0.3.0: binaries and assets of the upstream pak, with a
# PortalOS launcher. aarch64 only.
ID=pocket-controller VERSION=0.3.0.1  # 0.3.0 + PortalOS revision 1: TG5040 detection
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "pocket-controller: aarch64 only" >&2; exit 0; }
stage
zip="$(fetch https://github.com/fnune/pocket-controller/releases/download/v0.3.0/Pocket.Controller.pak.zip \
  6d14f466cf4904e73885ee2d89c3b1ca9f8030604a87530bc2c40412191d8251 pocket-controller-0.3.0.pak.zip)"
lic="$(fetch https://raw.githubusercontent.com/fnune/pocket-controller/v0.3.0/LICENSE \
  0d96a4ff68ad6d4b6f1f30f713b18d5184912ba8dd389f86aa7710db079abcb0 pocket-controller-LICENSE)"
tmp="$(mktemp -d)"
unzip -q -o "${zip}" -d "${tmp}"
cp "${tmp}/bin/arm64/pocket-controller" "${STAGE}/bin/pocket-controller"
cp "${tmp}/bin/arm64-gnu/pocket-controller-screen" "${STAGE}/bin/pocket-controller-screen"
cp -r "${tmp}/assets" "${STAGE}/assets"
chmod +x "${STAGE}/bin/"*
rm -rf "${tmp}"
cp "${lic}" "${STAGE}/licenses/pocket-controller-AGPL-3.0.txt"
printf 'pocket-controller 0.3.0 by fnune, AGPL-3.0.\nCorresponding source: https://github.com/fnune/pocket-controller/tree/v0.3.0\n' \
  >"${STAGE}/licenses/pocket-controller-SOURCE.txt"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "PAD" "#3fb37f" "#1c6b48"
finish
