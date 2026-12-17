#!/bin/sh
# Runs the NextUI pak in this folder (launch.sh) with the variables NextUI
# gives its paks. Its settings and downloads go to PortalOS/appdata/<id>,
# which updates and uninstalls keep.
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
exec sh ./launch.sh "$@"
