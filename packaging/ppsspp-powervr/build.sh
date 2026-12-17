#!/usr/bin/env bash
# PPSSPP 2.0 for PowerVR handhelds (PPSSPPSDL_TrimUI) for the Brick.
# Upstream release zip: PPSSPP_ZIP=<path>, else the copy PortalOS keeps in
# vendor/ppsspp2-tg5040 (same file the TG5040 SD image uses).
ID=ppsspp-powervr VERSION=2.0.0
source "$(dirname "$0")/../common.sh"
ZIP="${PPSSPP_ZIP:-${REPO_ROOT}/../PortalOS/vendor/ppsspp2-tg5040/ppsspp-powervr-handhelds-v2.0-trimui.1.zip}"
SHA=8bce17c4569a7d72ddd6372d83a2f0f856770c18a7528ef509d69f5c12d2851d
[[ -f "${ZIP}" ]] || { echo "missing ${ZIP} (https://github.com/JuggyMcNutty/ppsspp-powervr-handhelds/releases)" >&2; exit 1; }
[[ "$(sha256sum "${ZIP}" | cut -c1-64)" == "${SHA}" ]] || { echo "checksum mismatch: ${ZIP}" >&2; exit 1; }
stage
TMP="$(mktemp -d)"
unzip -q "${ZIP}" -d "${TMP}"
mkdir -p "${STAGE}/PSP"
cp -r "${TMP}/Emu/PSP/." "${STAGE}/PSP/"
rm -rf "${STAGE}/PSP/assets/debugger"   # web debugger, not used on the device
chmod +x "${STAGE}/PSP/PPSSPPSDL_TrimUI"
rm -rf "${TMP}"
cat > "${STAGE}/licenses/SOURCE.txt" <<'TXT'
PPSSPP is licensed under the GNU General Public License v2.0 or later.
Binary: PPSSPPSDL_TrimUI from ppsspp-powervr-handhelds v2.0-trimui.1
Source: https://github.com/JuggyMcNutty/ppsspp-powervr-handhelds (branch trimui)
Upstream: https://github.com/hrydgard/ppsspp
TXT
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "PSP" "#2b3f8c" "#111a3d"
finish
