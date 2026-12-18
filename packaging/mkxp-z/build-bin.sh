#!/usr/bin/env bash
# Cross-compiles standalone mkxp-z (aarch64, GLES2, <= GLIBC_2.28) for both
# Trimui Smart Pro (TG5040) and Trimui Smart Pro S (TG5050).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${REPO_ROOT}/.cache"
SRC="${CACHE}/mkxp-z-src"
BUILD="${CACHE}/mkxp-z-build"
OUT="${CACHE}/mkxp-z-out"
OPENAL_PREFIX="${CACHE}/openal-prefix"
TOOLCHAIN_IMAGE="${TG5040_TOOLCHAIN_IMAGE:-ghcr.io/loveretro/tg5040-toolchain:latest}"

mkdir -p "${CACHE}" "${BUILD}" "${OUT}" "${OPENAL_PREFIX}"

if [[ ! -d "${SRC}/.git" ]]; then
  echo "[mkxp-z] Cloning mkxp-z (dev branch)..."
  git clone --depth 1 -b dev https://github.com/mkxp-z/mkxp-z.git "${SRC}"
fi

# PortalOS patches (idempotent: skipped when already applied)
for p in "$(cd "$(dirname "$0")" && pwd)"/patches/*.patch; do
  [[ -f "${p}" ]] || continue
  if git -C "${SRC}" apply --reverse --check "${p}" 2>/dev/null; then
    echo "[mkxp-z] patch already applied: $(basename "${p}")"
  else
    echo "[mkxp-z] applying patch: $(basename "${p}")"
    git -C "${SRC}" apply "${p}"
  fi
done

if [[ ! -f "${CACHE}/openal-soft-1.23.1.tar.gz" ]]; then
  echo "[mkxp-z] Downloading OpenAL-Soft 1.23.1 (GCC 8.3 compatible)..."
  curl -fsSL -o "${CACHE}/openal-soft-1.23.1.tar.gz" \
    https://github.com/kcat/openal-soft/archive/refs/tags/1.23.1.tar.gz
fi

echo "[mkxp-z] Cross-compiling in ${TOOLCHAIN_IMAGE}..."
docker run --rm \
  -v "${SRC}:/src" \
  -v "${BUILD}:/build" \
  -v "${OUT}:/out" \
  -v "${CACHE}/openal-soft-1.23.1.tar.gz:/openal-soft-1.23.1.tar.gz:ro" \
  -v "${OPENAL_PREFIX}:/openal-prefix" \
  "${TOOLCHAIN_IMAGE}" \
  bash -lc '
    set -euo pipefail
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends \
      ninja-build cmake ruby ruby-dev bison gperf autoconf automake libtool \
      pkg-config xxd python3-pip git curl ca-certificates >/dev/null
    pip3 install --break-system-packages -q "meson>=1.4.0"

    SYSROOT="/opt/aarch64-nextui-linux-gnu/aarch64-nextui-linux-gnu/libc"
    TBIN="/opt/aarch64-nextui-linux-gnu/bin"

    # 1. Build static OpenAL-Soft 1.23.1 (compiles cleanly with GCC 8.3, unlike 1.24.3)
    if [ ! -f /openal-prefix/lib/libopenal.a ]; then
      echo "[mkxp-z] Building static OpenAL-Soft 1.23.1..."
      mkdir -p /tmp/openal-src /tmp/openal-build
      tar -xzf /openal-soft-1.23.1.tar.gz -C /tmp/openal-src --strip-components=1
      cmake -S /tmp/openal-src -B /tmp/openal-build -G Ninja \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
        -DCMAKE_C_COMPILER="${TBIN}/aarch64-nextui-linux-gnu-gcc" \
        -DCMAKE_CXX_COMPILER="${TBIN}/aarch64-nextui-linux-gnu-g++" \
        -DCMAKE_SYSROOT="${SYSROOT}" \
        -DCMAKE_FIND_ROOT_PATH="${SYSROOT}" \
        -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
        -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
        -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
        -DCMAKE_C_FLAGS="-O2 -mcpu=cortex-a53" \
        -DCMAKE_CXX_FLAGS="-O2 -mcpu=cortex-a53" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/openal-prefix \
        -DLIBTYPE=STATIC \
        -DALSOFT_UTILS=OFF \
        -DALSOFT_EXAMPLES=OFF \
        -DALSOFT_TESTS=OFF \
        -DALSOFT_BACKEND_ALSA=ON \
        -DALSOFT_BACKEND_OSS=ON \
        -DALSOFT_BACKEND_PULSEAUDIO=OFF \
        -DALSOFT_BACKEND_PIPEWIRE=OFF \
        -DALSOFT_BACKEND_JACK=OFF \
        -DALSOFT_BACKEND_PORTAUDIO=OFF \
        -DALSOFT_BACKEND_SDL2=OFF
      cmake --build /tmp/openal-build -j"$(nproc)"
      cmake --install /tmp/openal-build
      # Ensure static openal.pc works without requiring --static flag
      sed -i "s/^Libs: .*/Libs: -L\${libdir} -lopenal -lpthread -ldl -lm -lstdc++/" /openal-prefix/lib/pkgconfig/openal.pc
      sed -i "s/^Cflags: .*/Cflags: -I\${includedir} -I\${includedir}\/AL -DAL_LIBTYPE_STATIC/" /openal-prefix/lib/pkgconfig/openal.pc
    fi
    # Meson/pkg-config prepends sys_root to paths from openal.pc
    ln -sfn /openal-prefix "${SYSROOT}/openal-prefix"

    cat > /tmp/cross-aarch64.txt <<CROSS
[binaries]
c = '\''${TBIN}/aarch64-nextui-linux-gnu-gcc'\''
cpp = '\''${TBIN}/aarch64-nextui-linux-gnu-g++'\''
ar = '\''${TBIN}/aarch64-nextui-linux-gnu-ar'\''
strip = '\''${TBIN}/aarch64-nextui-linux-gnu-strip'\''
pkg-config = '\''pkg-config'\''
cmake = '\''cmake'\''

[built-in options]
c_args = ['\''--sysroot=${SYSROOT}'\'', '\''-O2'\'', '\''-mcpu=cortex-a53'\'']
cpp_args = ['\''--sysroot=${SYSROOT}'\'', '\''-O2'\'', '\''-mcpu=cortex-a53'\'']
c_link_args = ['\''--sysroot=${SYSROOT}'\'', '\''-L${SYSROOT}/usr/lib'\'']
cpp_link_args = ['\''--sysroot=${SYSROOT}'\'', '\''-L${SYSROOT}/usr/lib'\'']

[properties]
sys_root = '\''${SYSROOT}'\''
pkg_config_libdir = '\''/openal-prefix/lib/pkgconfig:${SYSROOT}/usr/lib/pkgconfig:${SYSROOT}/usr/share/pkgconfig'\''

[host_machine]
system = '\''linux'\''
cpu_family = '\''aarch64'\''
cpu = '\''aarch64'\''
endian = '\''little'\''
CROSS

    cd /src
    MESON_OPTS=(
      --cross-file /tmp/cross-aarch64.txt
      --buildtype=release
      -Dgfx_backend=gles
      -Daarch64_neon=enabled
      -Duse_miniffi=true
      -Dworkdir_current=true
      -Dsdl_system=enabled
      -Dzlib_system=enabled
      -Dopenal_system=enabled
      -Dphysfs_system=disabled
      -Dpixman_system=disabled
      -Druby_system=disabled
      -Dopenssl_system=disabled
      -Dsdl_image_system=disabled
      -Dsdl_ttf_system=disabled
      -Dsdl_sound_system=disabled
      -Duchardet_system=disabled
      -Dxxhash_system=disabled
      -Dvorbis_system=disabled
      -Dogg_system=disabled
      -Dtheora_system=disabled
      -Dlibyaml_system=disabled
      -Dfreetype_system=disabled
    )
    if [ ! -f /build/build.ninja ]; then
      meson setup /build "${MESON_OPTS[@]}"
    else
      meson setup /build --reconfigure "${MESON_OPTS[@]}"
    fi

    ninja -C /build -j"$(nproc)"
    mkdir -p /out
    cp -f /build/mkxp-z* /out/ 2>/dev/null || true
    find /build -maxdepth 4 -name "libruby*.so*" -exec cp -a {} /out/ \; 2>/dev/null || true
    ls -lh /out/
  '

echo "[mkxp-z] Verifying ELF & GLIBC versions:"
BIN="$(find "${OUT}" -maxdepth 1 -type f -executable -name 'mkxp-z*' | head -n 1)"
readelf -h "${BIN}" | grep Machine
readelf -d "${BIN}" | grep NEEDED
readelf -V "${BIN}" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sort -uV | tail -n 5
