#!/usr/bin/env bash
ID=rpgmaker-store VERSION=1.2.4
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
cp "${BIN_OUT}/rpgmaker-store" "${STAGE}/bin/rpgmaker-store"
chmod +x "${STAGE}/bin/rpgmaker-store"
cp "${REPO_ROOT}/catalogs/rpgmaker-xp-catalog.json" "${STAGE}/"
cp "${REPO_ROOT}/catalogs/rpgmaker-2k-catalog.json" "${STAGE}/"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "CAT" "#f59e0b" "#78350f"
finish
