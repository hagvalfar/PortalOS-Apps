#!/bin/sh
# Starts the Moonlight client of the TrimUI stock firmware
# (/usr/trimui/apps/moonlight), as the stock launcher does. Nothing is
# bundled. Idea from josegonzalez/trimui-brick-moonlight-pak (MIT).
ML=/usr/trimui/apps/moonlight

message() {
  [ -n "${PORTAL_MESSAGE_FILE:-}" ] && printf '%s\n' "$@" >"${PORTAL_MESSAGE_FILE}"
  printf '%s\n' "$@" >&2
}

if [ ! -f "${ML}/moonlightui" ]; then
  if [ "${PORTAL_LANG:-en}" = de ]; then
    message "Moonlight wurde nicht gefunden." "Es gehört zur TrimUI-Firmware (${ML})."
  else
    message "Moonlight was not found." "It is part of the TrimUI firmware (${ML})."
  fi
  exit 1
fi

cd "${ML}" || exit 1
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+${LD_LIBRARY_PATH}:}${ML}"
echo 1 >/tmp/stay_awake
./moonlightui
rc=$?
rm -f /tmp/stay_awake
exit "${rc}"
