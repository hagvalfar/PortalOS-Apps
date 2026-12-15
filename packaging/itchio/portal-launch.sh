#!/bin/sh
# Runs the NextUI pak in this folder (launch.sh) with the variables NextUI
# gives its paks. Its settings and downloads go to PortalOS/appdata/<id>,
# which updates and uninstalls keep.
export SDCARD_PATH="${PORTAL_SDCARD}" PLATFORM=tg5050 DEVICE=smartpros
export USERDATA_PATH="${PORTAL_DATA_DIR}/userdata"
export SHARED_USERDATA_PATH="${PORTAL_DATA_DIR}/shared"
export LOGS_PATH="${PORTAL_LOG_DIR}"
mkdir -p "${USERDATA_PATH}" "${SHARED_USERDATA_PATH}"
exec sh ./launch.sh "$@"
