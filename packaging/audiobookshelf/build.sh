#!/usr/bin/env bash
# Launcher only: portal-launch.sh downloads the upstream pak on the device
# (no redistribution, see there).
ID=audiobookshelf VERSION=0.4.1.1  # 0.4.1 + PortalOS revision 1: TG5040 detection
source "$(dirname "$0")/../common.sh"
stage
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "ABS" "#d9734e" "#8f3a1d"
finish
