#!/usr/bin/env bash
# Builds a static aarch64 innoextract 1.9 (zlib licence) for the RTP tab:
# the RPG Maker XP/VX/VX Ace RTPs are Inno Setup installers, which 7-Zip
# cannot open. Built-in charset conversion: a static binary cannot load the
# device's iconv modules. Output: .cache/innoextract-aarch64/{innoextract,LICENSE}.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${REPO_ROOT}/.cache/innoextract-aarch64"
mkdir -p "${OUT}"
docker run --rm -v "${OUT}:/out" debian:bookworm sh -c '
set -e
dpkg --add-architecture arm64 && apt-get -qq update >/dev/null
apt-get -qq install -y --no-install-recommends g++-aarch64-linux-gnu cmake make curl ca-certificates \
  libboost-iostreams-dev:arm64 libboost-filesystem-dev:arm64 libboost-date-time-dev:arm64 \
  libboost-system-dev:arm64 libboost-program-options-dev:arm64 \
  liblzma-dev:arm64 zlib1g-dev:arm64 libbz2-dev:arm64 >/dev/null 2>&1
cd /tmp && curl -fsSL -o ie.tar.gz https://github.com/dscharrer/innoextract/releases/download/1.9/innoextract-1.9.tar.gz
echo "6344a69fc1ed847d4ed3e272e0da5998948c6b828cb7af39c6321aba6cf88126  ie.tar.gz" | sha256sum -c -
tar xzf ie.tar.gz && cd innoextract-1.9 && mkdir b && cd b
cmake .. -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_C_COMPILER=aarch64-linux-gnu-gcc -DCMAKE_CXX_COMPILER=aarch64-linux-gnu-g++ \
  -DCMAKE_FIND_ROOT_PATH=/usr/aarch64-linux-gnu -DCMAKE_LIBRARY_ARCHITECTURE=aarch64-linux-gnu \
  -DCMAKE_BUILD_TYPE=Release -DUSE_STATIC_LIBS=ON -DWITH_CONV=builtin -DCMAKE_EXE_LINKER_FLAGS=-static \
  -DCMAKE_CXX_STANDARD_LIBRARIES="-lbz2 -lz -llzma" -DCMAKE_CXX_FLAGS="-O2 -mcpu=cortex-a53" >/tmp/cm.log 2>&1 \
  || { tail -30 /tmp/cm.log; exit 1; }
grep -i "charset\|conversion" /tmp/cm.log || true
make -j"$(nproc)" >/tmp/mk.log 2>&1 || { tail -30 /tmp/mk.log; exit 1; }
aarch64-linux-gnu-strip innoextract
cp innoextract /out/ && cp ../LICENSE /out/LICENSE
'
