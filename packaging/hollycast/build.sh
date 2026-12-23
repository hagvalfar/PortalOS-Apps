#!/usr/bin/env bash
ID=hollycast VERSION=1.4.6
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "hollycast: aarch64 only" >&2; exit 0; }

BIN_OUT="${CACHE}/hollycast/out"
if [[ ! -x "${BIN_OUT}/Hollycast" ]]; then
  "${RECIPE_DIR}/build-bin.sh"
fi

stage
rm -f "${STAGE}/build-bin.sh"
cp "${BIN_OUT}/Hollycast" "${STAGE}/bin/Hollycast"
chmod +x "${STAGE}/bin/Hollycast"
if [[ -d "${BIN_OUT}/lib" ]]; then
  mkdir -p "${STAGE}/lib"
  cp -a "${BIN_OUT}/lib/." "${STAGE}/lib/"
fi
[[ -f "${BIN_OUT}/LICENSE" ]] && cp "${BIN_OUT}/LICENSE" "${STAGE}/licenses/hollycast-GPLv2.txt"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "HC" "#e11d48" "#881337"
finish

