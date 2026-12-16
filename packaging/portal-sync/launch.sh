#!/bin/sh
set -u
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
export PORTAL_SDCARD="${PORTAL_SDCARD:-/mnt/SDCARD}"
export PORTAL_LANG="${PORTAL_LANG:-en}"
export PORTAL_SYNC_USB_HELPER="${APP_DIR}/usb_sync.sh"
chmod +x "${APP_DIR}/bin/portal-sync" "${APP_DIR}/usb_sync.sh" 2>/dev/null || true
exec "${APP_DIR}/bin/portal-sync"
