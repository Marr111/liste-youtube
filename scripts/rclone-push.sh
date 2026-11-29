#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=sync-common.sh
source "${SCRIPT_DIR}/sync-common.sh"

dry_run=()
if [[ "${1:-}" == "--dry-run" && "$#" -eq 1 ]]; then
  dry_run=(--dry-run)
elif [[ "$#" -ne 0 ]]; then
  printf 'Usage: %s [--dry-run]\n' "$0" >&2
  exit 2
fi

sync_prepare
sync_lock
sync_log "Pushing ${DEVICE_ID} journal."
"${WLSORTER_SYNC_BIN}" push "${dry_run[@]}"

if [[ -d "${SYNC_ROOT}/devices" ]]; then
  for app_dir in "${SYNC_ROOT}/devices"/pc-app-*; do
    [[ -d "${app_dir}" && ! -L "${app_dir}" ]] || continue
    app_dev="$(basename -- "${app_dir}")"
    [[ "${app_dev}" == "${DEVICE_ID}" ]] && continue
    sync_log "Pushing ${app_dev} journal."
    WLSORTER_DEVICE_ID="${app_dev}" "${WLSORTER_SYNC_BIN}" push "${dry_run[@]}"
  done
fi
