#!/usr/bin/env bash
# Packages standalone mkxp-z (aarch64, GLES2, <= GLIBC_2.28) for PortalOS
# (Trimui Smart Pro TG5040 and Smart Pro S TG5050).
ID=mkxp-z VERSION=2.4.2.15
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "mkxp-z: aarch64 only" >&2; exit 0; }

BIN_OUT="${CACHE}/mkxp-z-out"
if [[ ! -d "${BIN_OUT}" ]] || ! find "${BIN_OUT}" -maxdepth 1 -type f -executable -name 'mkxp-z*' | grep -q .; then
  "${RECIPE_DIR}/build-bin.sh"
fi

stage
rm -f "${STAGE}/build-bin.sh"

BIN="$(find "${BIN_OUT}" -maxdepth 1 -type f -executable -name 'mkxp-z*' | head -n 1)"
[[ -n "${BIN}" ]] || { echo "mkxp-z: compiled binary not found in ${BIN_OUT}" >&2; exit 1; }
cp "${BIN}" "${STAGE}/bin/mkxp-z"
chmod +x "${STAGE}/bin/mkxp-z"

# Bundle any shared libs produced alongside mkxp-z (e.g. libruby*.so*).
if find "${BIN_OUT}" -maxdepth 1 -name '*.so*' | grep -q .; then
  mkdir -p "${STAGE}/lib"
  cp -a "${BIN_OUT}"/*.so* "${STAGE}/lib/"
fi

# 7-Zip (static, official arm64 build) unpacks games that RPG Maker XP
# packed into one self-extracting .exe (LZX cabinet).
sz="$(fetch https://github.com/ip7z/7zip/releases/download/26.06/7z2606-linux-arm64.tar.xz \
  edcc408aacce77da5223728f2eceb5e9f6dc713b8a9df934ad21e2a7f7560627 7z2606-linux-arm64.tar.xz)"
tar xJf "${sz}" -C "${STAGE}/bin" 7zzs
chmod +x "${STAGE}/bin/7zzs"
tar xJf "${sz}" -O License.txt >"${STAGE}/licenses/7-Zip-License.txt"

# Preload scripts: PortalOS's message logger and mkxp-z's win32_wrap.rb
# (CC0), which emulates the Win32API calls of Windows-only game scripts.
mkdir -p "${STAGE}/preload"
cp "${RECIPE_DIR}/preload/portal.rb" "${RECIPE_DIR}/preload/rgss_compat.rb" "${STAGE}/preload/"
cp "${CACHE}/mkxp-z-src/scripts/preload/win32_wrap.rb" "${CACHE}/mkxp-z-src/scripts/preload/ruby_classic_wrap.rb" \
  "${STAGE}/preload/"

# License
if [[ -f "${CACHE}/mkxp-z-src/LICENSE.txt" ]]; then
  cp "${CACHE}/mkxp-z-src/LICENSE.txt" "${STAGE}/licenses/mkxp-z-GPLv2.txt"
elif [[ -f "${CACHE}/mkxp-z-src/LICENSE" ]]; then
  cp "${CACHE}/mkxp-z-src/LICENSE" "${STAGE}/licenses/mkxp-z-GPLv2.txt"
fi

"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "RPG" "#7c3aed" "#312e81"
finish
