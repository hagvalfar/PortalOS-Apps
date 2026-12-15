#!/usr/bin/env bash
ID=retroarch VERSION=1.0.0
source "$(dirname "$0")/../common.sh"
stage
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "RA" "#4c4f57" "#1d1f24"
finish
