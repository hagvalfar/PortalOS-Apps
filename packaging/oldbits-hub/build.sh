#!/usr/bin/env bash
# OldBits Hub: only the installer. The hub itself is proprietary software of
# oldbits.net and is downloaded on the device from OldBits' own catalogue.
ID=oldbits-hub VERSION=1.0.1
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "oldbits-hub: aarch64 only" >&2; exit 0; }
stage
cat > "${STAGE}/licenses/README.txt" <<'TXT'
This package contains only the PortalOS installer script (launch.sh, MIT).
OldBits Hub is proprietary software of OldBits (https://oldbits.net). It is
not included here; launch.sh downloads it from oldbits.net on the device and
installs it unchanged, as OldBits publishes it.
TXT
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "OB" "#22c55e" "#052e16"
finish
