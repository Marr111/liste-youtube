#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
UNIT_DIR="${XDG_CONFIG_HOME:-${HOME:?HOME must be set}/.config}/systemd/user"

if [[ "${PROJECT_DIR}" == *' '* ]]; then
  printf 'Systemd unit paths containing spaces are not supported: %s\n' "${PROJECT_DIR}" >&2
  exit 2
fi
if ! command -v systemctl >/dev/null 2>&1; then
  printf 'systemctl is required to install the user timer.\n' >&2
  exit 127
fi

mkdir -p -- "${UNIT_DIR}"
for unit in wlsorter-sync.service wlsorter-sync.timer; do
  sed "s|@PROJECT_DIR@|${PROJECT_DIR}|g" \
    "${SCRIPT_DIR}/systemd/${unit}.in" >"${UNIT_DIR}/${unit}.tmp"
  chmod 600 "${UNIT_DIR}/${unit}.tmp"
  mv -- "${UNIT_DIR}/${unit}.tmp" "${UNIT_DIR}/${unit}"
done
systemctl --user daemon-reload
systemctl --user enable --now wlsorter-sync.timer
printf 'Installed user timer: wlsorter-sync.timer\n'
