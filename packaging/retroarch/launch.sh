#!/bin/sh
# Starts the RetroArch that the TrimUI SD base (and so the PortalOS image)
# puts in /RetroArch. Nothing is bundled: without that folder this fails
# with a note in PortalOS/logs/retroarch.log.
RA_DIR="${PORTAL_SDCARD}/RetroArch"
if [ ! -x "${RA_DIR}/ra64.trimui" ] && [ ! -f "${RA_DIR}/ra64.trimui" ]; then
  echo "RetroArch not found: ${RA_DIR}/ra64.trimui is missing." >&2
  echo "It comes with the PortalOS SD image (TrimUI SD base)." >&2
  exit 1
fi
cd "${RA_DIR}" || exit 1
HOME="${RA_DIR}" exec ./ra64.trimui -v
