#!/bin/sh
# Audiobookshelf for NextUI (ExpandedPlum/ABS-NextUi) has no license that
# allows passing it on, so this package holds no copy of it: the first start
# downloads the official release from GitHub, checks its SHA-256 and unpacks
# it into PortalOS/appdata/audiobookshelf. Later starts use that copy.
VERSION=0.4.1
URL="https://github.com/ExpandedPlum/ABS-NextUi/releases/download/${VERSION}/Audiobookshelf.pak.zip"
SHA256=312d6aeac60300649109c8fc8188b99fbf503e6ce0763761392779284759abb2
PAK="${PORTAL_DATA_DIR}/pak-${VERSION}"

if [ ! -f "${PAK}/launch.sh" ]; then
  echo "downloading ${URL}"
  tmp="${PORTAL_DATA_DIR}/download.zip"
  rm -rf "${PORTAL_DATA_DIR}"/pak-* "${tmp}"  # older versions, half-done downloads
  curl -fsSL --connect-timeout 15 --retry 2 -o "${tmp}" "${URL}" || { echo "download failed (Wi-Fi?)"; exit 1; }
  got="$(sha256sum "${tmp}" | cut -c1-64)"
  if [ "${got}" != "${SHA256}" ]; then
    echo "checksum mismatch: ${got}"
    rm -f "${tmp}"
    exit 1
  fi
  mkdir -p "${PAK}.part"
  unzip -q -o "${tmp}" -d "${PAK}.part" || { rm -rf "${PAK}.part" "${tmp}"; exit 1; }
  rm -f "${tmp}"
  mv "${PAK}.part" "${PAK}"
fi

# Platform: PortalOS >= 0.50 exports PORTAL_PLATFORM / PORTAL_NEXTUI_DEVICE;
# older versions reported tg5050 on every device, so fall back to the OTA
# device id PortalOS keeps on the card.
# NextUI names the Brick PLATFORM=tg5040 DEVICE=brick; PortalOS calls it tg3040.
if [ -n "${PORTAL_NEXTUI_DEVICE:-}" ]; then
  PLATFORM="${PORTAL_PLATFORM}" DEVICE="${PORTAL_NEXTUI_DEVICE}"
else
  PLATFORM="$(cat "${PORTAL_SDCARD:-/mnt/SDCARD}/PortalOS/ota_device.txt" 2>/dev/null | tr -cd 'a-z0-9')"
  case "${PLATFORM}" in
    tg3040) DEVICE=brick ;;
    tg5040) DEVICE=smartpro ;;
    *) PLATFORM=tg5050 DEVICE=smartpros ;;
  esac
fi
[ "${PLATFORM}" = tg3040 ] && PLATFORM=tg5040
export SDCARD_PATH="${PORTAL_SDCARD}" PLATFORM DEVICE
export USERDATA_PATH="${PORTAL_DATA_DIR}/userdata"
export SHARED_USERDATA_PATH="${PORTAL_DATA_DIR}/shared"
export LOGS_PATH="${PORTAL_LOG_DIR}"
mkdir -p "${USERDATA_PATH}" "${SHARED_USERDATA_PATH}"
cd "${PAK}" || exit 1
exec sh ./launch.sh "$@"
