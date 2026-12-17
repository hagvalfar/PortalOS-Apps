#!/usr/bin/env bash
# Cross-compiles Flycast Standalone v2.7 (aarch64, GLES3/GLES2, <= GLIBC_2.28)
# for Trimui Smart Pro (TG5040), Smart Pro S (TG5050), and Trimui Brick (TG3040).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${REPO_ROOT}/.cache/flycast"
SRC="${CACHE}/src"
BUILD="${CACHE}/build"
OUT="${CACHE}/out"
TOOLCHAIN_IMAGE="${TG5040_TOOLCHAIN_IMAGE:-ghcr.io/loveretro/tg5040-toolchain:latest}"

mkdir -p "${CACHE}" "${BUILD}" "${OUT}"

if [[ ! -d "${SRC}/.git" ]]; then
  echo "[flycast] Cloning flyinghead/flycast v2.7 (with submodules)..."
  git clone --depth 1 --branch v2.7 --recurse-submodules --shallow-submodules \
    https://github.com/flyinghead/flycast.git "${SRC}"
fi

if [[ ! -f "${CACHE}/curl-8.5.0.tar.gz" ]]; then
  echo "[flycast] Downloading curl 8.5.0 (for static libcurl)..."
  curl -fsSL -o "${CACHE}/curl-8.5.0.tar.gz.part" \
    "https://github.com/curl/curl/releases/download/curl-8_5_0/curl-8.5.0.tar.gz"
  mv "${CACHE}/curl-8.5.0.tar.gz.part" "${CACHE}/curl-8.5.0.tar.gz"
fi

echo "[flycast] Cross-compiling in ${TOOLCHAIN_IMAGE}..."
docker run --rm \
  -v "${SRC}:/src" \
  -v "${BUILD}:/build" \
  -v "${OUT}:/out" \
  -v "${CACHE}/curl-8.5.0.tar.gz:/curl.tar.gz:ro" \
  "${TOOLCHAIN_IMAGE}" \
  bash -lc '
    set -euo pipefail
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends cmake ninja-build pkg-config git python3 >/dev/null

    SYSROOT="/opt/aarch64-nextui-linux-gnu/aarch64-nextui-linux-gnu/libc"
    TBIN="/opt/aarch64-nextui-linux-gnu/bin"
    PREFIX="/build/prefix"
    mkdir -p "${PREFIX}/lib/cmake/SDL2"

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

    cat > "${PREFIX}/lib/cmake/SDL2/SDL2Config.cmake" <<SDL
add_library(SDL2::SDL2 SHARED IMPORTED)
set_target_properties(SDL2::SDL2 PROPERTIES
  IMPORTED_LOCATION "${SYSROOT}/usr/lib/libSDL2-2.0.so.0"
  INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include/SDL2"
)
set(SDL2_FOUND TRUE)
set(SDL2_INCLUDE_DIRS "${SYSROOT}/usr/include/SDL2")
set(SDL2_LIBRARIES SDL2::SDL2)
SDL
    cat > "${PREFIX}/lib/cmake/SDL2/SDL2ConfigVersion.cmake" <<SDLV
set(PACKAGE_VERSION "2.26.0")
set(PACKAGE_VERSION_COMPATIBLE TRUE)
set(PACKAGE_VERSION_EXACT FALSE)
SDLV

    export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"
    export PKG_CONFIG_LIBDIR="${PREFIX}/lib/pkgconfig:${SYSROOT}/usr/lib/pkgconfig:${SYSROOT}/usr/share/pkgconfig"

    if [ ! -f "${PREFIX}/lib/libcurl.a" ]; then
      echo "[flycast] Building static libcurl 8.5.0..."
      mkdir -p /tmp/curl-src /tmp/curl-bld
      tar -xzf /curl.tar.gz -C /tmp/curl-src --strip-components=1
      cmake -S /tmp/curl-src -B /tmp/curl-bld -G Ninja \
        -DCMAKE_TOOLCHAIN_FILE=/tmp/tc.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="${PREFIX}" \
        -DBUILD_SHARED_LIBS=OFF \
        -DBUILD_CURL_EXE=OFF \
        -DBUILD_TESTING=OFF \
        -DHTTP_ONLY=ON \
        -DCURL_USE_OPENSSL=ON \
        -DCURL_USE_LIBPSL=OFF \
        -DCURL_USE_LIBSSH2=OFF \
        -DUSE_LIBIDN2=OFF \
        -DCURL_DISABLE_LDAP=ON \
        -DCURL_ZSTD=OFF \
        -DCURL_BROTLI=OFF
      cmake --build /tmp/curl-bld -j"$(nproc)"
      cmake --install /tmp/curl-bld
    fi

    # Workaround GCC 8.3 AArch64 ICE in sh4_interrupts.cpp (__static_initialization_and_destruction_0)
    python3 - <<PY
p = "/src/core/hw/sh4/sh4_interrupts.cpp"
s = open(p).read()
s = s.replace("#pragma GCC optimize(\"O0\")\n", "")
if "getInterruptSourceList()" not in s:
    s = s.replace(
        "static const InterptSourceList_Entry InterruptSourceList[sh4_INT_ID_COUNT] =",
        "static const InterptSourceList_Entry* getInterruptSourceList() {\nstatic const InterptSourceList_Entry list[sh4_INT_ID_COUNT] ="
    )
    s = s.replace("InterruptSourceList[isrc]", "getInterruptSourceList()[isrc]")
if "return list;" not in s:
    s = s.replace("};\n\n//Maps siid", "};\nreturn list;\n}\n\n//Maps siid")
open(p, "w").write(s)
PY

    # Workaround GCC 8.3 C++17 lacking C++20 designated initializers in desktop CJK fontconfig block
    python3 - <<PY
p = "/src/core/ui/gui_font.cpp"
s = open(p).read()
if "// portalos-gcc8-skip" not in s:
    s = s.replace(
        "\tregisterFont(fonts,\t\t{ .lang=\"cjk\",",
        "#if 0 // portalos-gcc8-skip\n\tregisterFont(fonts,\t\t{ .lang=\"cjk\","
    )
    s = s.replace("\t// TODO BSD, iOS, ...", "#endif\n\t// TODO BSD, iOS, ...")
    open(p, "w").write(s)
PY

    # Workaround GCC 8.3 requiring -lstdc++fs for std::filesystem (used by tinygettext)
    if ! grep -q "portalos-gcc8-stdc++fs" /src/CMakeLists.txt; then
      cat >> /src/CMakeLists.txt <<STDCFS

# portalos-gcc8-stdc++fs
target_link_libraries(flycast PRIVATE stdc++fs)
STDCFS
    fi

    if [ ! -f /build/build.ninja ]; then
    cmake -S /src -B /build -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE=/tmp/tc.cmake \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_C_FLAGS_RELEASE="-O2 -DNDEBUG" \
      -DCMAKE_CXX_FLAGS_RELEASE="-O2 -DNDEBUG" \
      -DCMAKE_PREFIX_PATH="${PREFIX};${SYSROOT}/usr" \
      -DUSE_GLES=ON \
      -DUSE_VULKAN=OFF \
      -DUSE_HOST_SDL=ON \
      -DUSE_ALSA=ON \
      -DUSE_PULSEAUDIO=OFF \
      -DUSE_OSS=OFF \
      -DUSE_LIBAO=OFF \
      -DUSE_LUA=OFF \
      -DUSE_BREAKPAD=OFF \
      -DUSE_DISCORD=OFF \
      -DENABLE_DREAMLINK_DEVICES=OFF \
      -DUSE_OPENMP=ON \
      -DENABLE_MODEM=OFF \
      -DENABLE_OPENDISC=OFF \
      -DENABLE_LTO=OFF \
      -DTEST_AUTOMATION=OFF \
      -DUSE_HOST_LIBZIP=OFF \
      -DUSE_HOST_GLSLANG=OFF \
      -DCURL_INCLUDE_DIR="${PREFIX}/include" \
      -DCURL_LIBRARY="${PREFIX}/lib/libcurl.a" \
      -DCMAKE_EXE_LINKER_FLAGS="-L${SYSROOT}/usr/lib -lssl -lcrypto -lz -lasound -lpthread -ldl -lm"
    fi

    cmake --build /build --target flycast -j"$(nproc)"
    cp -f /build/flycast /out/flycast
    "${TBIN}/aarch64-nextui-linux-gnu-strip" /out/flycast
    mkdir -p /out/lib
    for so in libssl.so.1.1 libcrypto.so.1.1 libpng12.so.0; do
      if [ -f "${SYSROOT}/usr/lib/${so}" ]; then
        cp -L "${SYSROOT}/usr/lib/${so}" "/out/lib/${so}"
      fi
    done
    cp -f /src/LICENSE /out/LICENSE 2>/dev/null || true
    ls -lh /out/flycast /out/lib/
  '

echo "[flycast] Verifying ELF & GLIBC versions:"
readelf -h "${OUT}/flycast" | grep Machine
readelf -d "${OUT}/flycast" | grep NEEDED
readelf -V "${OUT}/flycast" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sort -uV | tail -n 5
