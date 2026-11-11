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
sync_log 'Starting pull → worker → push.'
WLSORTER_SYNC_LOCK_HELD=1 "${SCRIPT_DIR}/rclone-pull.sh" "${dry_run[@]}"
if [[ "${#dry_run[@]}" -gt 0 ]]; then
  WLSORTER_SYNC_LOCK_HELD=1 "${SCRIPT_DIR}/rclone-push.sh" "${dry_run[@]}"
  sync_log 'Dry run complete; worker was not started.'
  exit 0
fi

worker_status=0
if [[ ! -x "${WLSORTER_BIN}" ]]; then
  sync_log "Worker is not executable: ${WLSORTER_BIN}"
  worker_status=127
elif "${WLSORTER_BIN}" run-once; then
  sync_log 'Worker run completed.'
else
  worker_status=$?
  sync_log "Worker run failed with exit status ${worker_status}; pushing completed local work."
fi

WLSORTER_SYNC_LOCK_HELD=1 "${SCRIPT_DIR}/rclone-push.sh"
exit "${worker_status}"
