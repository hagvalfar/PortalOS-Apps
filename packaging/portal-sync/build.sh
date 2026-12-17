#!/usr/bin/env bash
# PortalOS Sync: native SDL2 + SDL2_ttf device-to-device & USB sync app.
# Built with the TG5040 toolchain (glibc <= 2.28) so the single aarch64 binary
# runs on both Trimui Smart Pro (TG5040) and Trimui Smart Pro S (TG5050).
ID=portal-sync VERSION=1.1.1
source "$(dirname "$0")/../common.sh"

stage

if [[ "${ARCH}" == "aarch64" ]]; then
  TOOLCHAIN_IMAGE="${TG5040_TOOLCHAIN_IMAGE:-ghcr.io/loveretro/tg5040-toolchain:latest}"
  docker run --rm -u "$(id -u):$(id -g)" \
    -v "${RECIPE_DIR}/src:/src:ro" \
    -v "${REPO_ROOT}/packaging/lib:/plib:ro" \
    -v "${STAGE}/bin:/out" \
    "${TOOLCHAIN_IMAGE}" \
    bash -lc '
      /opt/aarch64-nextui-linux-gnu/bin/aarch64-nextui-linux-gnu-g++ \
        --sysroot=/opt/aarch64-nextui-linux-gnu/aarch64-nextui-linux-gnu/libc \
        -O2 -std=c++17 -Wall -Wextra \
        -I/opt/aarch64-nextui-linux-gnu/aarch64-nextui-linux-gnu/libc/usr/include/SDL2 -I/plib \
        /src/main.cpp -o /out/portal-sync \
        -lSDL2 -lSDL2_ttf -lpthread -lstdc++fs
    '
else
  c++ -O2 -std=c++17 -Wall -Wextra \
    $(pkg-config --cflags SDL2_ttf sdl2) -I"${REPO_ROOT}/packaging/lib" \
    "${RECIPE_DIR}/src/main.cpp" -o "${STAGE}/bin/portal-sync" \
    $(pkg-config --libs SDL2_ttf sdl2) -lpthread
fi

chmod +x "${STAGE}/bin/portal-sync" "${STAGE}/usb_sync.sh"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "SY" "#23a6d5" "#14498a"
finish
