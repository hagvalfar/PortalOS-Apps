#!/usr/bin/env bash
ID=rpgmaker-store VERSION=1.3.3
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "rpgmaker-store: aarch64 only" >&2; exit 0; }

TOOLCHAIN_IMAGE="${TG5040_TOOLCHAIN_IMAGE:-ghcr.io/loveretro/tg5040-toolchain:latest}"
BIN_OUT="${CACHE}/rpgmaker-store"
mkdir -p "${BIN_OUT}"

echo "[rpgmaker-store] Cross-compiling in ${TOOLCHAIN_IMAGE}..."
docker run --rm \
  -v "${RECIPE_DIR}/src:/src:ro" \
  -v "${REPO_ROOT}/packaging/lib:/plib:ro" \
  -v "${BIN_OUT}:/out" \
  "${TOOLCHAIN_IMAGE}" \
  bash -lc '
    set -euo pipefail
    SYSROOT="/opt/aarch64-nextui-linux-gnu/aarch64-nextui-linux-gnu/libc"
    TBIN="/opt/aarch64-nextui-linux-gnu/bin"
    "${TBIN}/aarch64-nextui-linux-gnu-g++" \
      --sysroot="${SYSROOT}" -O2 -mcpu=cortex-a53 -std=c++17 -pthread \
      -I"${SYSROOT}/usr/include/SDL2" -I/opt/aarch64-nextui-linux-gnu/include -I/plib \
      /src/main.cpp -o /out/rpgmaker-store \
      -L"${SYSROOT}/usr/lib" -lSDL2 -lSDL2_ttf -lz -lpthread -lstdc++fs
    "${TBIN}/aarch64-nextui-linux-gnu-strip" /out/rpgmaker-store
  '

stage
rm -f "${STAGE}/build-innoextract.sh"
cp "${BIN_OUT}/rpgmaker-store" "${STAGE}/bin/rpgmaker-store"
chmod +x "${STAGE}/bin/rpgmaker-store"
cp "${REPO_ROOT}/catalogs/rpgmaker-xp-catalog.json" "${STAGE}/"
cp "${REPO_ROOT}/catalogs/rpgmaker-2k-catalog.json" "${STAGE}/"
# RTP tab: 7-Zip opens the 2000/2003 RTP installers (NSIS), innoextract the
# XP/VX/VX Ace ones (Inno Setup).
mkdir -p "${STAGE}/licenses"
sz="$(fetch https://github.com/ip7z/7zip/releases/download/26.06/7z2606-linux-arm64.tar.xz \
  edcc408aacce77da5223728f2eceb5e9f6dc713b8a9df934ad21e2a7f7560627 7z2606-linux-arm64.tar.xz)"
tar xJf "${sz}" -C "${STAGE}/bin" 7zzs
tar xJf "${sz}" -O License.txt >"${STAGE}/licenses/7-Zip-License.txt"
IE="${CACHE}/innoextract-aarch64"
[[ -x "${IE}/innoextract" && -f "${IE}/liblzma.so.5" ]] || "${RECIPE_DIR}/build-innoextract.sh"
cp "${IE}/innoextract" "${STAGE}/bin/innoextract"
mkdir -p "${STAGE}/lib"
cp "${IE}/liblzma.so.5" "${STAGE}/lib/liblzma.so.5"
echo "liblzma (XZ Utils 5.8): BSD Zero Clause License (0BSD), https://tukaani.org/xz/" >"${STAGE}/licenses/liblzma.txt"
cp "${IE}/LICENSE" "${STAGE}/licenses/innoextract-LICENSE.txt"
chmod +x "${STAGE}/bin/7zzs" "${STAGE}/bin/innoextract"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "CAT" "#f59e0b" "#78350f"
finish
