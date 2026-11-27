#!/usr/bin/env bash
# Copy-only rclone sync script for Android Termux (no sync/bisync/delete).
set -euo pipefail

REMOTE="${RCLONE_REMOTE:-gdrive}"
REMOTE_PATH="${REMOTE_PATH:-}"
DRIVE_ROOT_FOLDER_ID="${RCLONE_DRIVE_ROOT_FOLDER_ID:-}"
SYNC_ROOT="${WLSORTER_SYNC_ROOT:-/sdcard/Documents/YTLibrary}"
DEVICE_ID="${WLSORTER_DEVICE_ID:-}"

dry_run=()
if [[ "${1:-}" == "--dry-run" ]]; then
  dry_run=(--dry-run)
fi

if [[ -z "${DRIVE_ROOT_FOLDER_ID}" && -z "${REMOTE_PATH}" ]]; then
  printf 'Imposta RCLONE_DRIVE_ROOT_FOLDER_ID oppure REMOTE_PATH.\n' >&2
  exit 2
fi

mkdir -p -- "${SYNC_ROOT}/devices"

drive_opts=()
if [[ -n "${DRIVE_ROOT_FOLDER_ID}" ]]; then
  drive_opts=(--drive-root-folder-id "${DRIVE_ROOT_FOLDER_ID}")
fi

remote_root="${REMOTE}:${REMOTE_PATH}"
if [[ -n "${REMOTE_PATH}" ]]; then
  remote_devices="${REMOTE}:${REMOTE_PATH}/devices"
else
  remote_devices="${REMOTE}:devices"
fi

# Preflight read-only
rclone lsd "${drive_opts[@]}" "${remote_root}" >/dev/null

# PULL: scarica solo i file protocollo degli altri dispositivi
pull_filters=()
if [[ -n "${DEVICE_ID}" ]]; then
  pull_filters+=(--filter "- /devices/${DEVICE_ID}/**")
fi
rclone copy "${remote_root}" "${SYNC_ROOT}" \
  "${drive_opts[@]}" \
  --ignore-existing --fast-list \
  "${pull_filters[@]}" \
  --filter "- *.part" \
  --filter "+ /format.json" \
  --filter "+ /devices/*/meta.json" \
  --filter "+ /devices/*/journal/**/*.jsonl" \
  --filter "- *" \
  "${dry_run[@]}"

# PUSH: carica solo i dispositivi locali phone-* (o DEVICE_ID)
if [[ -n "${DEVICE_ID}" ]]; then
  targets=("${SYNC_ROOT}/devices/${DEVICE_ID}")
else
  shopt -s nullglob
  targets=("${SYNC_ROOT}"/devices/phone*)
  shopt -u nullglob
fi

for dir in "${targets[@]}"; do
  [[ -d "${dir}" ]] || continue
  dev="$(basename -- "${dir}")"
  rclone copy "${dir}" "${remote_devices}/${dev}" \
    "${drive_opts[@]}" \
    --ignore-existing --fast-list \
    --filter "- *.part" \
    --filter "+ /meta.json" \
    --filter "+ /journal/**/*.jsonl" \
    --filter "- *" \
    "${dry_run[@]}"
done

printf 'Sync Termux completato (%s).\n' "${SYNC_ROOT}"
