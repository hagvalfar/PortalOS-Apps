# Shared helpers for packaging/<id>/build.sh. Sourced, not run.
#
# A recipe sets ID and VERSION, calls `stage` to start a clean app folder,
# copies its files in and calls `finish`. The result is
# build/<arch>/<id>-<version>.zip plus its catalog entry (build/<arch>/<id>.json).
#
#   PORTALAPP_ARCH=aarch64 (default, the device) or x86_64 (test build that
#   runs on a Linux PC with scripts/build-pc.sh of PortalOS)
#   PORTALAPP_URL_BASE=<url>  download location written into the entry

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RECIPE_DIR="$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)"
ARCH="${PORTALAPP_ARCH:-aarch64}"
CACHE="${REPO_ROOT}/.cache"
OUT="${REPO_ROOT}/build/${ARCH}"
mkdir -p "${CACHE}" "${OUT}"

# fetch <url> <sha256> <cache name>: download once, verify, print the path.
fetch() {
  local url="$1" sha="$2" name="$3" file="${CACHE}/$3"
  if [[ ! -f "${file}" ]]; then
    curl -fsSL --retry 3 -o "${file}.part" "${url}"
    mv "${file}.part" "${file}"
  fi
  if [[ "$(sha256sum "${file}" | cut -c1-64)" != "${sha}" ]]; then
    echo "checksum mismatch for ${name} (${url})" >&2
    rm -f "${file}"
    exit 1
  fi
  echo "${file}"
}

# pick <aarch64 value> <x86_64 value>
pick() {
  if [[ "${ARCH}" == "aarch64" ]]; then echo "$1"; else echo "$2"; fi
}

stage() {
  STAGE="${OUT}/stage/${ID}"
  rm -rf "${STAGE}"
  mkdir -p "${STAGE}/bin" "${STAGE}/licenses"
  # Recipe files: app.json, scripts, icon, notes (not build.sh).
  find "${RECIPE_DIR}" -maxdepth 1 -type f ! -name build.sh -exec cp {} "${STAGE}/" \;
  [[ -d "${RECIPE_DIR}/files" ]] && cp -r "${RECIPE_DIR}/files/." "${STAGE}/"
  # Helpers shared by the service recipes.
  if grep -q '"type": *"service"' "${STAGE}/app.json"; then
    cp "${REPO_ROOT}/packaging/lib/service.sh" "${STAGE}/bin/portal-service.sh"
  fi
  chmod +x "${STAGE}"/*.sh "${STAGE}/bin/"* 2>/dev/null || true
  # The version lives in the recipe's app.json.
  local v
  v="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "${STAGE}/app.json")"
  [[ "${v}" == "${VERSION}" ]] || { echo "${ID}: app.json has ${v}, build.sh ${VERSION}" >&2; exit 1; }
}

finish() {
  local zip="${OUT}/${ID}-${VERSION}.zip"
  local url="${PORTALAPP_URL_BASE:-https://github.com/hagvalfar/PortalOS-Apps/releases/download/${ID}-v${VERSION}}/${ID}-${VERSION}.zip"
  python3 "${REPO_ROOT}/tools/portalapp.py" pack "${STAGE}" -o "${zip}" --url "${url}" \
    --entry "${OUT}/${ID}.json" >/dev/null
  echo "${zip}"
}
