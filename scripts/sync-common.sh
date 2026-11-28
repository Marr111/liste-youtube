#!/usr/bin/env bash
set -euo pipefail

SYNC_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SYNC_SCRIPT_DIR}/.." && pwd -P)"

sync_prepare() {
  : "${HOME:?HOME must be set}"
  SYNC_ROOT="${WLSORTER_SYNC_ROOT:-${SYNC_ROOT:-${PROJECT_DIR}/YTLibrarySync}}"
  if [[ -z "${WLSORTER_DEVICE_ID:-}" && -z "${DEVICE_ID:-}" ]]; then
    local cfg_path="${WLSORTER_DATA_DIR:-${HOME}/.local/share/wlsorter}/config.json"
    if [[ -f "${cfg_path}" ]]; then
      DEVICE_ID="$(python3 -c 'import json, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
    val = data.get("device_id")
    if isinstance(val, str) and val:
        print(val)
except Exception:
    pass' "${cfg_path}" 2>/dev/null || true)"
    fi
  fi
  DEVICE_ID="${WLSORTER_DEVICE_ID:-${DEVICE_ID:-pc-worker}}"
  WLSORTER_SYNC_BIN="${WLSORTER_SYNC_BIN:-${PROJECT_DIR}/.venv/bin/wlsorter-sync}"
  WLSORTER_BIN="${WLSORTER_BIN:-${PROJECT_DIR}/.venv/bin/wlsorter}"

  if [[ ! -d "${SYNC_ROOT}" || -L "${SYNC_ROOT}" ]]; then
    printf 'SYNC_ROOT must be an existing, non-symlink directory: %s\n' "${SYNC_ROOT}" >&2
    return 2
  fi
  if [[ ! "${DEVICE_ID}" =~ ^[A-Za-z0-9_-]{1,64}$ ]]; then
    printf 'Invalid DEVICE_ID: %s\n' "${DEVICE_ID}" >&2
    return 2
  fi
  if [[ -L "${SYNC_ROOT}/.logs" ]]; then
    printf 'Log directory must not be a symbolic link: %s\n' "${SYNC_ROOT}/.logs" >&2
    return 2
  fi
  mkdir -p -- "${SYNC_ROOT}/.logs"
  LOG_FILE="${SYNC_ROOT}/.logs/sync-$(date -u +%Y%m%dT%H%M%SZ)-$$.log"
  exec > >(tee -a "${LOG_FILE}") 2>&1
  export WLSORTER_SYNC_ROOT="${SYNC_ROOT}"
  export WLSORTER_DEVICE_ID="${DEVICE_ID}"

  if [[ ! -x "${WLSORTER_SYNC_BIN}" ]]; then
    printf 'Sync wrapper is not executable: %s\n' "${WLSORTER_SYNC_BIN}" >&2
    return 127
  fi
}

sync_log() {
  printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

sync_lock() {
  if [[ "${WLSORTER_SYNC_LOCK_HELD:-0}" == "1" ]]; then
    return 0
  fi
  exec 9>"${SYNC_ROOT}/.wlsorter-sync.lock"
  if ! flock -n 9; then
    sync_log 'Another sync process holds the lock.'
    return 75
  fi
}
