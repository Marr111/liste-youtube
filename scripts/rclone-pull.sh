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
sync_log "Pulling other devices into ${SYNC_ROOT}."
"${WLSORTER_SYNC_BIN}" pull "${dry_run[@]}"
