#!/usr/bin/env bash
# Cheat Downloader: pure sh + curl PSP CWCheat database updater (TG5050 & TG5040).
ID=cheat-downloader VERSION=1.0.0
source "$(dirname "$0")/../common.sh"
stage
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "CD" "#e6a825" "#8f4d0e"
finish
