#!/usr/bin/env bash
# PortMaster, TrimUI edition (PortsMaster/PortMaster-GUI release
# 2026.12.14-0830, MIT), bundled as is and unpacked on first start.
ID=portmaster VERSION=2026.12.22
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

# The stock python 3.10.4 has no xml package and no pyexpat, which
# harbourmaster needs; built once from the CPython source (docker toolchain).
py="$(fetch https://www.python.org/ftp/python/3.10.4/Python-3.10.4.tar.xz \
  80bf925f571da436b35210886cf79f6eb5fa5d6c571316b73568343451f77a19 Python-3.10.4.tar.xz)"
PYEXT="${CACHE}/pyext-3.10.4"
[[ -f "${PYEXT}/pyexpat.cpython-310-aarch64-linux-gnu.so" ]] ||
  "${RECIPE_DIR}/pyext/build-pyext.sh" "${py}" "${PYEXT}"
mkdir -p "${STAGE}/pyext"
cp -r "${PYEXT}/xml" "${PYEXT}/pyexpat.cpython-310-aarch64-linux-gnu.so" "${STAGE}/pyext/"
cp "${PYEXT}/LICENSE-python.txt" "${STAGE}/licenses/Python-PSF.txt"
cp "${PYEXT}/LICENSE-expat.txt" "${STAGE}/licenses/expat-MIT.txt"
# PortalOS theme for PortMaster, made from PortMaster's default theme.
TH="${STAGE}/theme/portalos"
mkdir -p "${TH}"
pyl="$(mktemp -d)"
unzip -p "${zip}" Apps/PortMaster/PortMaster/pylibs.zip >"${pyl}/pylibs.zip"
unzip -q "${pyl}/pylibs.zip" 'pylibs/default_theme/*' -d "${pyl}"
python3 "${RECIPE_DIR}/theme/make_theme.py" "${pyl}/pylibs/default_theme/theme.json" "${TH}/theme.json"
cp "${pyl}/pylibs/default_theme/"{buttons.png,no-image.jpg,pointenfedde.png} "${TH}/"
# PortalRetro theme: one colour scheme per PortalRetro theme of PortalOS.
TR="${STAGE}/theme/portalretro"
python3 "${RECIPE_DIR}/theme/make_retro_theme.py" "${pyl}/pylibs/default_theme/theme.json" "${TR}"
cp "${pyl}/pylibs/default_theme/"{buttons.png,no-image.jpg,pointenfedde.png} "${TR}/"
cp "${RECIPE_DIR}/theme/"{PortalSans.ttf,PixelifySans.ttf,scroll.wav} "${TR}/"
rm -rf "${pyl}"
python3 "${RECIPE_DIR}/theme/make_background.py" "${TH}/background.png"
cp "${RECIPE_DIR}/theme/"{PortalSans.ttf,scroll.wav,screenshot.png} "${TH}/"
cp "${RECIPE_DIR}/theme/OFL.txt" "${STAGE}/licenses/PortalSans-OFL.txt"
cp "${RECIPE_DIR}/theme/OFL-PixelifySans.txt" "${STAGE}/licenses/PixelifySans-OFL.txt"

finish
