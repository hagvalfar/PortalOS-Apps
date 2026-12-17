#!/bin/sh
# pocket-controller 0.3.0 (fnune, AGPL-3.0), unchanged upstream binaries.
# Source: https://github.com/fnune/pocket-controller/tree/v0.3.0
# The on-screen view uses the PortalOS font; there is no minui-presenter on
# the stock firmware, so errors only go to the log.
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
export PLATFORM DEVICE

# USB file transfer (MTP) and pocket-controller both use the USB gadget.
if [ -f /tmp/portal_mtp_active ] && [ -f "${PORTAL_SDCARD}/PortalOS/usb_mtp.sh" ]; then
  echo "stopping USB file transfer" >&2
  sh "${PORTAL_SDCARD}/PortalOS/usb_mtp.sh" stop || true
fi

font="${PORTAL_SDCARD}/PortalOS/assets/fonts/PortalSans-Bold.ttf"
set -- --state-dir "${PORTAL_DATA_DIR}/state"
if [ -f "${font}" ]; then
  set -- "$@" --screen ./bin/pocket-controller-screen --font "${font}" --assets ./assets
fi

echo 1 >/tmp/stay_awake
./bin/pocket-controller "$@"
status=$?
./bin/pocket-controller recover
rm -f /tmp/stay_awake
exit "${status}"
