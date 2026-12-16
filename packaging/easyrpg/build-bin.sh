#!/usr/bin/env bash
# Cross-compiles standalone EasyRPG Player 0.8.1.1 (aarch64, SDL2, <= GLIBC_2.28)
# for Trimui Smart Pro (TG5040), Smart Pro S (TG5050), and Trimui Brick (TG3040).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${REPO_ROOT}/.cache/easyrpg"
OUT="${CACHE}/out"
TOOLCHAIN_IMAGE="${TG5040_TOOLCHAIN_IMAGE:-ghcr.io/loveretro/tg5040-toolchain:latest}"

mkdir -p "${CACHE}" "${OUT}"

fetch_tar() {
  local url="$1" dst="$2"
  if [[ ! -f "${dst}" ]]; then
    echo "[easyrpg] Downloading $(basename "${dst}")..."
    curl -fsSL -o "${dst}.part" "${url}"
    mv "${dst}.part" "${dst}"
  fi
}

fetch_tar "https://github.com/fmtlib/fmt/archive/refs/tags/10.2.1.tar.gz" "${CACHE}/fmt-10.2.1.tar.gz"
fetch_tar "https://github.com/benhoyt/inih/archive/refs/tags/r58.tar.gz" "${CACHE}/inih-r58.tar.gz"
fetch_tar "https://github.com/EasyRPG/liblcf/archive/refs/tags/0.8.1.tar.gz" "${CACHE}/liblcf-0.8.1.tar.gz"
fetch_tar "https://github.com/EasyRPG/Player/archive/refs/tags/0.8.1.1.tar.gz" "${CACHE}/easyrpg-player-0.8.1.1.tar.gz"

echo "[easyrpg] Cross-compiling in ${TOOLCHAIN_IMAGE}..."
docker run --rm \
  -v "${CACHE}:/cache" \
  -v "${OUT}:/out" \
  "${TOOLCHAIN_IMAGE}" \
  bash -lc '
    set -euo pipefail
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends cmake ninja-build pkg-config xz-utils >/dev/null

    SYSROOT="/opt/aarch64-nextui-linux-gnu/aarch64-nextui-linux-gnu/libc"
    TBIN="/opt/aarch64-nextui-linux-gnu/bin"
    PREFIX="/tmp/easyrpg-prefix"
    mkdir -p "${PREFIX}" /tmp/build

    cat > /tmp/tc.cmake <<TC
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER ${TBIN}/aarch64-nextui-linux-gnu-gcc)
set(CMAKE_CXX_COMPILER ${TBIN}/aarch64-nextui-linux-gnu-g++)
set(CMAKE_SYSROOT ${SYSROOT})
set(CMAKE_FIND_ROOT_PATH ${PREFIX} ${SYSROOT})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(CMAKE_C_FLAGS_INIT "-O2 -mcpu=cortex-a53")
set(CMAKE_CXX_FLAGS_INIT "-O2 -mcpu=cortex-a53")
TC

    export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"
    export PKG_CONFIG_LIBDIR="${PREFIX}/lib/pkgconfig:${SYSROOT}/usr/lib/pkgconfig:${SYSROOT}/usr/share/pkgconfig"

    # 1. fmt 10.2.1 (static)
    mkdir -p /tmp/build/fmt-src /tmp/build/fmt-bld
    tar -xzf /cache/fmt-10.2.1.tar.gz -C /tmp/build/fmt-src --strip-components=1
    cmake -S /tmp/build/fmt-src -B /tmp/build/fmt-bld -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE=/tmp/tc.cmake \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="${PREFIX}" \
      -DFMT_TEST=OFF -DFMT_DOC=OFF -DBUILD_SHARED_LIBS=OFF
    cmake --build /tmp/build/fmt-bld -j"$(nproc)"
    cmake --install /tmp/build/fmt-bld

    # 1b. inih r58 (static C + C++ INIReader)
    mkdir -p /tmp/build/inih-src "${PREFIX}/include" "${PREFIX}/lib"
    tar -xzf /cache/inih-r58.tar.gz -C /tmp/build/inih-src --strip-components=1
    "${TBIN}/aarch64-nextui-linux-gnu-gcc" --sysroot="${SYSROOT}" -O2 -mcpu=cortex-a53 -c /tmp/build/inih-src/ini.c -o /tmp/build/inih-src/ini.o
    "${TBIN}/aarch64-nextui-linux-gnu-g++" --sysroot="${SYSROOT}" -O2 -mcpu=cortex-a53 -I/tmp/build/inih-src -c /tmp/build/inih-src/cpp/INIReader.cpp -o /tmp/build/inih-src/INIReader.o
    "${TBIN}/aarch64-nextui-linux-gnu-ar" rcs "${PREFIX}/lib/libinih.a" /tmp/build/inih-src/ini.o
    "${TBIN}/aarch64-nextui-linux-gnu-ar" rcs "${PREFIX}/lib/libINIReader.a" /tmp/build/inih-src/INIReader.o /tmp/build/inih-src/ini.o
    cp /tmp/build/inih-src/ini.h /tmp/build/inih-src/cpp/INIReader.h "${PREFIX}/include/"

    # 2. liblcf 0.8.1 (static, no ICU needed — uses built-in encodings)
    mkdir -p /tmp/build/lcf-src /tmp/build/lcf-bld
    tar -xzf /cache/liblcf-0.8.1.tar.gz -C /tmp/build/lcf-src --strip-components=1
    cmake -S /tmp/build/lcf-src -B /tmp/build/lcf-bld -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE=/tmp/tc.cmake \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="${PREFIX}" \
      -DBUILD_SHARED_LIBS=OFF \
      -DLIBLCF_ENABLE_TOOLS=OFF \
      -DLIBLCF_ENABLE_TESTS=OFF \
      -DLIBLCF_ENABLE_XML=OFF \
      -DLIBLCF_WITH_ICU=OFF \
      -DINIH_INCLUDE_DIR="${PREFIX}/include" \
      -DINIH_LIBRARY="${PREFIX}/lib/libinih.a" \
      -DINIREADER_INCLUDE_DIR="${PREFIX}/include" \
      -DINIREADER_LIBRARY="${PREFIX}/lib/libINIReader.a"
    cmake --build /tmp/build/lcf-bld -j"$(nproc)"
    cmake --install /tmp/build/lcf-bld

    # 3. EasyRPG Player 0.8.1.1 (standalone SDL2)
    mkdir -p /tmp/build/player-src /tmp/build/player-bld
    tar -xzf /cache/easyrpg-player-0.8.1.1.tar.gz -C /tmp/build/player-src --strip-components=1
    cmake -S /tmp/build/player-src -B /tmp/build/player-bld -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE=/tmp/tc.cmake \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_PREFIX_PATH="${PREFIX};${SYSROOT}/usr" \
      -DPLAYER_TARGET_PLATFORM=SDL2 \
      -DPLAYER_ENABLE_TESTS=OFF \
      -DPLAYER_ENABLE_DRWAV=ON \
      -DPLAYER_WITH_FMMIDI=ON \
      -DPLAYER_WITH_OGGVORBIS=ON \
      -DPLAYER_WITH_FREETYPE=ON \
      -DPLAYER_WITH_HARFBUZZ=OFF \
      -DPLAYER_WITH_MPG123=OFF \
      -DPLAYER_WITH_WILDMIDI=OFF \
      -DPLAYER_WITH_FLUIDSYNTH=OFF \
      -DPLAYER_WITH_FLUIDLITE=OFF \
      -DPLAYER_WITH_LIBXMP=OFF \
      -DPLAYER_WITH_SPEEXDSP=OFF \
      -DPLAYER_WITH_OPUS=OFF \
      -DPLAYER_WITH_LIBSNDFILE=OFF \
      -DPLAYER_WITH_Lhasa=OFF
    cmake --build /tmp/build/player-bld -j"$(nproc)"

    cp -f /tmp/build/player-bld/easyrpg-player /out/easyrpg-player
    "${TBIN}/aarch64-nextui-linux-gnu-strip" /out/easyrpg-player
    cp -f /tmp/build/player-src/COPYING /out/COPYING
    ls -lh /out/easyrpg-player
  '

echo "[easyrpg] Verifying ELF & GLIBC versions:"
readelf -h "${OUT}/easyrpg-player" | grep Machine
readelf -d "${OUT}/easyrpg-player" | grep NEEDED
readelf -V "${OUT}/easyrpg-player" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sort -uV | tail -n 5
