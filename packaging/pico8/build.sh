#!/usr/bin/env bash
# PICO-8 launcher. Bundles only the gamepad mapping and default config for
# tg5050 from josegonzalez/minui-pico-8-pak 0.13.0 (MIT); PICO-8 itself is
# the user's own copy.
ID=pico8 VERSION=1.0.0
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "pico8: aarch64 only" >&2; exit 0; }
stage
zip="$(fetch https://github.com/josegonzalez/minui-pico-8-pak/releases/download/0.13.0/PICO.pak.zip \
  b8332c1cb0e8fdb87de7b65fa4c0ad313780ba8372adce4e6f2e330eb89b2f6a minui-pico-8-pak-0.13.0.zip)"
unzip -p "${zip}" controllers/tg5050.txt >"${STAGE}/sdl_controllers.txt"
unzip -p "${zip}" config/tg5050.txt >"${STAGE}/config.txt"
unzip -p "${zip}" LICENSE >"${STAGE}/licenses/minui-pico-8-pak-MIT.txt"
[[ -s "${STAGE}/sdl_controllers.txt" && -s "${STAGE}/config.txt" ]]
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "P8" "#ff004d" "#7e2553"
finish
