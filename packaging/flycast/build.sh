#!/usr/bin/env bash
ID=flycast VERSION=2.7.0.1
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "flycast: aarch64 only" >&2; exit 0; }

BIN_OUT="${CACHE}/flycast/out"
if [[ ! -x "${BIN_OUT}/flycast" ]]; then
  "${RECIPE_DIR}/build-bin.sh"
fi

stage
rm -f "${STAGE}/build-bin.sh"
cp "${BIN_OUT}/flycast" "${STAGE}/bin/flycast"
chmod +x "${STAGE}/bin/flycast"
if [[ -d "${BIN_OUT}/lib" ]]; then
  mkdir -p "${STAGE}/lib"
  cp -a "${BIN_OUT}/lib/." "${STAGE}/lib/"
fi
[[ -f "${BIN_OUT}/LICENSE" ]] && cp "${BIN_OUT}/LICENSE" "${STAGE}/licenses/flycast-GPLv2.txt"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "DC" "#f97316" "#9a3412"
finish
