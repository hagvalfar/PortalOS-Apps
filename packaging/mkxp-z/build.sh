#!/usr/bin/env bash
# Packages standalone mkxp-z (aarch64, GLES2, <= GLIBC_2.28) for PortalOS
# (Trimui Smart Pro TG5040 and Smart Pro S TG5050).
ID=mkxp-z VERSION=2.4.2.1
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "mkxp-z: aarch64 only" >&2; exit 0; }

BIN_OUT="${CACHE}/mkxp-z-out"
if [[ ! -d "${BIN_OUT}" ]] || ! find "${BIN_OUT}" -maxdepth 1 -type f -executable -name 'mkxp-z*' | grep -q .; then
  "${RECIPE_DIR}/build-bin.sh"
fi

stage
rm -f "${STAGE}/build-bin.sh"

BIN="$(find "${BIN_OUT}" -maxdepth 1 -type f -executable -name 'mkxp-z*' | head -n 1)"
[[ -n "${BIN}" ]] || { echo "mkxp-z: compiled binary not found in ${BIN_OUT}" >&2; exit 1; }
cp "${BIN}" "${STAGE}/bin/mkxp-z"
chmod +x "${STAGE}/bin/mkxp-z"

# Bundle any shared libs produced alongside mkxp-z (e.g. libruby*.so*).
if find "${BIN_OUT}" -maxdepth 1 -name '*.so*' | grep -q .; then
  mkdir -p "${STAGE}/lib"
  cp -a "${BIN_OUT}"/*.so* "${STAGE}/lib/"
fi

# License
if [[ -f "${CACHE}/mkxp-z-src/LICENSE.txt" ]]; then
  cp "${CACHE}/mkxp-z-src/LICENSE.txt" "${STAGE}/licenses/mkxp-z-GPLv2.txt"
elif [[ -f "${CACHE}/mkxp-z-src/LICENSE" ]]; then
  cp "${CACHE}/mkxp-z-src/LICENSE" "${STAGE}/licenses/mkxp-z-GPLv2.txt"
fi

"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "RPG" "#7c3aed" "#312e81"
finish
