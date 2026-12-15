#!/bin/sh
# Starts your own PICO-8 (the 64-bit Raspberry Pi build from lexaloffle.com)
# in Splore. Put pico8_64 and pico8.dat into /Bios/PICO on the SD card.
# Carts live in /Roms/PICO8, screenshots go to /Screenshots. Quit with
# PICO-8's pause menu (START) -> "shutdown pico-8".
BIOS="${PORTAL_SDCARD}/Bios/PICO"
CARTS="${PORTAL_SDCARD}/Roms/PICO8"
SHOTS="${PORTAL_SDCARD}/Screenshots"

message() {
  [ -n "${PORTAL_MESSAGE_FILE:-}" ] && printf '%s\n' "$@" >"${PORTAL_MESSAGE_FILE}"
  printf '%s\n' "$@" >&2
}

pico_bin=""
for b in pico8_64 pico8; do
  if [ -f "${BIOS}/${b}" ]; then
    pico_bin="${b}"
    break
  fi
done
if [ -z "${pico_bin}" ] || [ ! -f "${BIOS}/pico8.dat" ]; then
  mkdir -p "${BIOS}"
  if [ "${PORTAL_LANG:-en}" = de ]; then
    message "PICO-8 wurde nicht gefunden." "Kopiere pico8_64 und pico8.dat (Raspberry-Pi-Version)" "von lexaloffle.com nach /Bios/PICO auf der SD-Karte."
  else
    message "PICO-8 was not found." "Copy pico8_64 and pico8.dat (Raspberry Pi version)" "from lexaloffle.com to /Bios/PICO on the SD card."
  fi
  exit 1
fi
chmod +x "${BIOS}/${pico_bin}" 2>/dev/null || true
mkdir -p "${CARTS}" "${SHOTS}"

# Gamepad mapping for the Smart Pro S and a config for the 1280x720 panel
# (from josegonzalez/minui-pico-8-pak, MIT). The config is only installed
# once: PICO-8 saves its own settings into it.
cmp -s ./sdl_controllers.txt "${HOME}/sdl_controllers.txt" 2>/dev/null ||
  cp -f ./sdl_controllers.txt "${HOME}/sdl_controllers.txt"
[ -f "${HOME}/config.txt" ] || cp -f ./config.txt "${HOME}/config.txt"

echo 1 >/tmp/stay_awake
cd "${BIOS}" || exit 1
if [ -n "${1:-}" ] && [ -f "$1" ]; then
  "./${pico_bin}" -home "${HOME}" -joystick 0 -root_path "${CARTS}" -desktop "${SHOTS}" -run "$1"
else
  "./${pico_bin}" -home "${HOME}" -joystick 0 -root_path "${CARTS}" -desktop "${SHOTS}" -splore
fi
rc=$?
rm -f /tmp/stay_awake
echo "pico-8 exited with ${rc}" >&2
exit "${rc}"
