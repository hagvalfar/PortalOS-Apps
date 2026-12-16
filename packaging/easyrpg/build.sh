#!/usr/bin/env bash
ID=easyrpg VERSION=0.8.1.1
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "easyrpg: aarch64 only" >&2; exit 0; }

BIN_OUT="${CACHE}/easyrpg/out"
if [[ ! -x "${BIN_OUT}/easyrpg-player" ]]; then
  "${RECIPE_DIR}/build-bin.sh"
fi

stage
rm -f "${STAGE}/build-bin.sh"
cp "${BIN_OUT}/easyrpg-player" "${STAGE}/bin/easyrpg-player"
chmod +x "${STAGE}/bin/easyrpg-player"
if [[ -d "${BIN_OUT}/lib" ]]; then
  mkdir -p "${STAGE}/lib"
  cp -a "${BIN_OUT}/lib/"*.so* "${STAGE}/lib/"
fi
[[ -f "${BIN_OUT}/COPYING" ]] && cp "${BIN_OUT}/COPYING" "${STAGE}/licenses/easyrpg-GPLv3.txt"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "2K3" "#10b981" "#064e3b"
finish
