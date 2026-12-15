#!/usr/bin/env bash
# Builds what the stock python 3.10.4 of the Smart Pro S lacks for
# PortMaster: the pure-python `xml` package and the `pyexpat` extension
# (with its bundled expat), cross-compiled with the TG5050 toolchain (docker).
# Usage: build-pyext.sh <Python-3.10.4.tar.xz> <out dir>
# The out dir gets xml/, pyexpat.cpython-310-aarch64-linux-gnu.so and
# LICENSE-python.txt / LICENSE-expat.txt.
set -euo pipefail
SRC_TAR="$(realpath "$1")"
OUT_DIR="$(realpath -m "$2")"
IMAGE="${TG5050_TOOLCHAIN_IMAGE:-ghcr.io/loveretro/tg5050-toolchain:latest}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

tar -xJf "${SRC_TAR}" -C "${WORK}"
mkdir -p "${OUT_DIR}"
docker run --rm -v "${WORK}/Python-3.10.4:/src" -w /src "${IMAGE}" bash -ec '
  CC=/opt/aarch64-nextui-linux-gnu/bin/aarch64-nextui-linux-gnu-gcc
  # Only pyconfig.h is needed from configure.
  export PATH=/opt/aarch64-nextui-linux-gnu/bin:$PATH
  CC=$CC AR=aarch64-nextui-linux-gnu-ar READELF=aarch64-nextui-linux-gnu-readelf ./configure --host=aarch64-linux-gnu --build=x86_64-linux-gnu \
    --enable-shared --disable-ipv6 --without-ensurepip \
    ac_cv_file__dev_ptmx=yes ac_cv_file__dev_ptc=no >/tmp/configure.log 2>&1 ||
    { tail -30 /tmp/configure.log; exit 1; }
  $CC -shared -fPIC -O2 -fwrapv -DNDEBUG \
    -DXML_POOR_ENTROPY=1 -DHAVE_EXPAT_CONFIG_H=1 -DUSE_PYEXPAT_CAPI \
    -I. -IInclude -IModules/expat \
    Modules/pyexpat.c Modules/expat/xmlparse.c Modules/expat/xmlrole.c Modules/expat/xmltok.c \
    -o /src/pyexpat.cpython-310-aarch64-linux-gnu.so
  /opt/aarch64-nextui-linux-gnu/bin/aarch64-nextui-linux-gnu-strip --strip-unneeded \
    /src/pyexpat.cpython-310-aarch64-linux-gnu.so
  chown -R '"$(id -u):$(id -g)"' /src
'
S="${WORK}/Python-3.10.4"
rm -rf "${OUT_DIR}/xml"
cp -r "${S}/Lib/xml" "${OUT_DIR}/xml"
find "${OUT_DIR}/xml" -name __pycache__ -prune -exec rm -rf {} +
cp "${S}/pyexpat.cpython-310-aarch64-linux-gnu.so" "${OUT_DIR}/"
cp "${S}/LICENSE" "${OUT_DIR}/LICENSE-python.txt"
cp "${S}/Modules/expat/COPYING" "${OUT_DIR}/LICENSE-expat.txt"
