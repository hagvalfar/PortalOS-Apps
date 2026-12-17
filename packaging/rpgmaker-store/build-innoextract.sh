#!/usr/bin/env bash
# Builds innoextract 1.9 (zlib licence) for the RTP tab: the RPG Maker XP/VX/
# VX Ace RTPs are Inno Setup installers, which 7-Zip cannot open.
#
# Built with the TG5040 toolchain against the firmware's glibc (a fully static
# binary from a newer glibc aborted on the device), with Boost 1.74, libstdc++
# and libgcc linked in statically; bzip2 (built from source) and zlib too.
# liblzma.so.5 from the toolchain is bundled next to it (lib/).
# Output: .cache/innoextract-aarch64/{innoextract,LICENSE}.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${REPO_ROOT}/.cache"
OUT="${CACHE}/innoextract-aarch64"
TOOLCHAIN_IMAGE="${TG5040_TOOLCHAIN_IMAGE:-ghcr.io/loveretro/tg5040-toolchain:latest}"
mkdir -p "${OUT}"

get() {  # url sha256 file
  [[ -f "${CACHE}/$3" ]] || curl -fsSL -o "${CACHE}/$3" "$1"
  echo "$2  ${CACHE}/$3" | sha256sum -c - >/dev/null
}
get https://archives.boost.io/release/1.74.0/source/boost_1_74_0.tar.bz2 \
  83bfc1507731a0906e387fc28b7ef5417d591429e51e788417fe9ff025e116b1 boost_1_74_0.tar.bz2
get https://sourceware.org/pub/bzip2/bzip2-1.0.8.tar.gz \
  ab5a03176ee106d3f0fa90e381da478ddae405918153cca248e682cd0c4a2269 bzip2-1.0.8.tar.gz
get https://github.com/dscharrer/innoextract/releases/download/1.9/innoextract-1.9.tar.gz \
  6344a69fc1ed847d4ed3e272e0da5998948c6b828cb7af39c6321aba6cf88126 innoextract-1.9.tar.gz

docker run --rm \
  -v "${CACHE}/boost_1_74_0.tar.bz2:/src/boost.tar.bz2:ro" \
  -v "${CACHE}/innoextract-1.9.tar.gz:/src/ie.tar.gz:ro" \
  -v "${CACHE}/bzip2-1.0.8.tar.gz:/src/bzip2.tar.gz:ro" \
  -v "${OUT}:/out" \
  "${TOOLCHAIN_IMAGE}" bash -lc '
set -euo pipefail
apt-get -qq update >/dev/null && apt-get -qq install -y --no-install-recommends g++ bzip2 >/dev/null 2>&1
T=/opt/aarch64-nextui-linux-gnu
SYSROOT=${T}/aarch64-nextui-linux-gnu/libc
CXX=${T}/bin/aarch64-nextui-linux-gnu-g++
CC=${T}/bin/aarch64-nextui-linux-gnu-gcc
cd /tmp && tar xzf /src/bzip2.tar.gz
cd /tmp && tar xjf /src/boost.tar.bz2 && cd boost_1_74_0
env -u CC -u CXX -u CFLAGS -u CXXFLAGS -u LDFLAGS CC=/usr/bin/gcc CXX=/usr/bin/g++ ./bootstrap.sh --with-toolset=gcc --with-libraries=iostreams,filesystem,date_time,system,program_options >/tmp/bs.log 2>&1 || { tail -20 /tmp/bs.log; exit 1; }
echo "using gcc : aarch64 : ${CXX} : <compileflags>--sysroot=${SYSROOT} <compileflags>-O2 <compileflags>-mcpu=cortex-a53 ;" > user-config.jam
./b2 -j"$(nproc)" --user-config=user-config.jam toolset=gcc-aarch64 target-os=linux architecture=arm address-model=64 \
  link=static runtime-link=shared threading=multi variant=release \
  -sNO_LZMA=1 -sNO_ZSTD=1 -sZLIB_INCLUDE=${SYSROOT}/usr/include -sBZIP2_SOURCE=/tmp/bzip2-1.0.8 \
  --prefix=/tmp/boost install >/tmp/b2.log 2>&1 || { tail -30 /tmp/b2.log; exit 1; }
cd /tmp && tar xzf /src/ie.tar.gz && cd innoextract-1.9 && mkdir b && cd b
cat > tc.cmake <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER ${CC})
set(CMAKE_CXX_COMPILER ${CXX})
set(CMAKE_SYSROOT ${SYSROOT})
set(CMAKE_FIND_ROOT_PATH ${SYSROOT} /tmp/boost)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
EOF
cmake .. -DCMAKE_TOOLCHAIN_FILE=tc.cmake -DCMAKE_BUILD_TYPE=Release -DBOOST_ROOT=/tmp/boost -DBoost_NO_SYSTEM_PATHS=ON \
  -DUSE_STATIC_LIBS=ON -DWITH_CONV=builtin \
  -DCMAKE_CXX_FLAGS="-O2 -mcpu=cortex-a53" -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc" \
  -DCMAKE_CXX_STANDARD_LIBRARIES="-Wl,-Bstatic -lz -Wl,-Bdynamic -llzma" >/tmp/cm.log 2>&1 \
  || { tail -40 /tmp/cm.log; exit 1; }
grep -i "charset\|lzma\|Boost" /tmp/cm.log | head -8 || true
make -j"$(nproc)" >/tmp/mk.log 2>&1 || { tail -30 /tmp/mk.log; exit 1; }
${T}/bin/aarch64-nextui-linux-gnu-strip innoextract
cp innoextract /out/ && cp ../LICENSE /out/LICENSE
# Bundled: the firmware may lack liblzma.
cp -L ${SYSROOT}/usr/lib/liblzma.so.5 /out/liblzma.so.5 && ${T}/bin/aarch64-nextui-linux-gnu-strip /out/liblzma.so.5
'
