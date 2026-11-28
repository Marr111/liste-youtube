"""Additive folder and rclone transports for immutable journal files."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import json
import logging
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from collections.abc import Sequence

logger = logging.getLogger("wlsorter.sync")
_DEVICE_ID = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
_DRIVE_FOLDER_ID = re.compile(r"^[A-Za-z0-9_-]{10,128}$")
_MONTH = re.compile(r"^\d{4}-(?:0[1-9]|1[0-2])$")
_SEGMENT = re.compile(r"^[0-7][0-9A-HJKMNP-TV-Z]{25}\.jsonl$")


class TransportError(RuntimeError):
    """The configured transport cannot safely complete an additive copy."""


def _validate_device_id(device_id: str) -> None:
    if not _DEVICE_ID.fullmatch(device_id):
        raise ValueError("device_id must contain only ASCII letters, numbers, '_' or '-'")


def _absolute_path(path: Path | str) -> Path:
    absolute = Path(os.path.abspath(Path(path).expanduser()))
    for candidate in (absolute, *absolute.parents):
        if candidate.is_symlink():
            raise TransportError(f"symbolic links are not allowed in transport paths: {candidate}")
    return absolute


def _protocol_file(relative: Path) -> bool:
    parts = relative.parts
    if parts == ("format.json",):
        return True
    if len(parts) == 3 and parts[0] == "devices" and parts[2] == "meta.json":
        return bool(_DEVICE_ID.fullmatch(parts[1]))
    return (
        len(parts) == 5
        and parts[0] == "devices"
        and bool(_DEVICE_ID.fullmatch(parts[1]))
        and parts[2] == "journal"
        and bool(_MONTH.fullmatch(parts[3]))
        and bool(_SEGMENT.fullmatch(parts[4]))
    )


def copy_additive(
    source: Path | str,
    destination: Path | str,
    *,
    exclude_device: str | None = None,
    only_device: str | None = None,
) -> int:
    """Copy missing protocol files only; never overwrite or remove destination data."""
    if exclude_device is not None and only_device is not None:
        raise ValueError("exclude_device and only_device cannot be combined")
    for device_id in (exclude_device, only_device):
        if device_id is not None:
            _validate_device_id(device_id)
    source_root = _absolute_path(source)
    destination_root = _absolute_path(destination)
    if source_root.is_symlink() or not source_root.is_dir():
        raise TransportError(f"source is not a regular directory: {source_root}")
    source_resolved = source_root.resolve()
    destination_resolved = destination_root.resolve()
    if (
        source_resolved == destination_resolved
        or source_resolved.is_relative_to(destination_resolved)
        or destination_resolved.is_relative_to(source_resolved)
    ):
        raise TransportError("source and destination directories must not overlap")
    destination_root.mkdir(parents=True, exist_ok=True)
    if destination_root.is_symlink():
        raise TransportError(f"destination must not be a symbolic link: {destination_root}")

    copied = 0
    for source_path in sorted(source_root.rglob("*")):
        if source_path.is_symlink():
            raise TransportError(f"symbolic links are not allowed in transport roots: {source_path}")
        if not source_path.is_file():
            continue
        relative = source_path.relative_to(source_root)
        if source_path.name.endswith(".part") or not _protocol_file(relative):
            continue
        device_id = relative.parts[1] if relative.parts[0] == "devices" else None
        if exclude_device == device_id or (only_device is not None and device_id not in {None, only_device}):
            continue

        target = destination_root / relative
        parent = target.parent
        missing_parents = []
        while parent != destination_root:
            if parent.is_symlink():
                raise TransportError(f"symbolic link in destination path: {parent}")
            missing_parents.append(parent)
            parent = parent.parent
        for directory in reversed(missing_parents):
            directory.mkdir(exist_ok=True)
        if target.is_symlink():
            raise TransportError(f"symbolic link in destination path: {target}")
        if target.exists():
            continue

        descriptor, temporary_name = tempfile.mkstemp(
            prefix=f".{target.name}.",
            suffix=".part",
            dir=target.parent,
        )
        temporary_path = Path(temporary_name)
        try:
            with source_path.open("rb") as source_file, os.fdopen(descriptor, "wb") as target_file:
                shutil.copyfileobj(source_file, target_file)
                target_file.flush()
                os.fsync(target_file.fileno())
            try:
                os.link(temporary_path, target)
            except FileExistsError:
                continue
            directory_fd = os.open(target.parent, os.O_RDONLY)
            try:
                os.fsync(directory_fd)
            finally:
                os.close(directory_fd)
            copied += 1
        finally:
            temporary_path.unlink(missing_ok=True)
    return copied


class FolderTransport:
    """Local transport for tests and explicitly selected folder-to-folder copies."""

    def pull(self, remote_root: Path | str, sync_root: Path | str, device_id: str) -> int:
        return copy_additive(remote_root, sync_root, exclude_device=device_id)

    def push(self, sync_root: Path | str, remote_root: Path | str, device_id: str) -> int:
        return copy_additive(sync_root, remote_root, only_device=device_id)


@dataclass(frozen=True)
class RcloneTransport:
    executable: str
    remote: str
    remote_path: str
    sync_root: Path
    device_id: str
    drive_root_folder_id: str | None = None

    def __post_init__(self) -> None:
        _validate_device_id(self.device_id)
        sync_root = _absolute_path(Path(self.sync_root).expanduser())
        object.__setattr__(self, "sync_root", sync_root)
        if not re.fullmatch(r"[A-Za-z0-9_-]+", self.remote):
            raise ValueError("remote must be a configured rclone remote name")
        if self.drive_root_folder_id is not None and not _DRIVE_FOLDER_ID.fullmatch(
            self.drive_root_folder_id
        ):
            raise ValueError("drive_root_folder_id must be a valid Google Drive folder ID")
        if self.remote_path:
            if (
                self.remote_path.startswith("/")
                or any(part in {"", ".", ".."} for part in self.remote_path.split("/"))
            ):
                raise ValueError("remote_path must be a clean relative path")
        elif not self.drive_root_folder_id:
            raise ValueError("remote_path must be non-empty unless drive_root_folder_id is set")
        if not sync_root.is_dir():
            raise TransportError(f"sync root is not a regular directory: {sync_root}")

    @property
    def remote_root(self) -> str:
        return f"{self.remote}:{self.remote_path}"

    def _remote_subpath(self, subpath: str) -> str:
        return f"{self.remote_root}/{subpath}" if self.remote_path else f"{self.remote}:{subpath}"

    def _drive_options(self) -> list[str]:
        if not self.drive_root_folder_id:
            return []
        return ["--drive-root-folder-id", self.drive_root_folder_id]

    def _run(self, arguments: Sequence[str]) -> None:
        command = [self.executable, *arguments]
        logger.info("Running transport command: %s", " ".join(command))
        try:
            subprocess.run(command, check=True)
        except FileNotFoundError as error:
            raise TransportError(f"rclone executable not found: {self.executable}") from error
        except subprocess.CalledProcessError as error:
            raise TransportError(
                f"rclone {arguments[0]} failed with exit status {error.returncode}"
            ) from error

    def _preflight(self) -> None:
        self._run(["lsd", *self._drive_options(), self.remote_root])

    def _copy_options(self, dry_run: bool) -> list[str]:
        options = [
            *self._drive_options(),
            "--ignore-existing",
            "--fast-list",
            "--transfers",
            "4",
            "--checkers",
            "8",
            "--retries",
            "3",
            "--low-level-retries",
            "10",
            "--stats",
            "1s",
            "--stats-one-line",
        ]
        if dry_run:
            options.append("--dry-run")
        return options

    def pull(self, *, dry_run: bool = False) -> None:
        self._preflight()
        self._run(
            [
                "copy",
                self.remote_root,
                str(self.sync_root),
                *self._copy_options(dry_run),
                "--filter",
                f"- /devices/{self.device_id}/**",
                "--filter",
                "- *.part",
                "--filter",
                "+ /format.json",
                "--filter",
                "+ /devices/*/meta.json",
                "--filter",
                "+ /devices/*/journal/**/*.jsonl",
                "--filter",
                "- *",
            ]
        )

    def push(self, *, dry_run: bool = False) -> None:
        source = self.sync_root / "devices" / self.device_id
        if source.is_symlink() or not source.is_dir():
            raise TransportError(f"device journal directory is not available: {source}")
        self._preflight()
        self._run(
            [
                "copy",
                str(source),
                self._remote_subpath(f"devices/{self.device_id}"),
                *self._copy_options(dry_run),
                "--filter",
                "- *.part",
                "--filter",
                "+ /meta.json",
                "--filter",
                "+ /journal/**/*.jsonl",
                "--filter",
                "- *",
            ]
        )


def _load_sync_config() -> dict[str, object]:
    data_dir = Path(os.environ.get("WLSORTER_DATA_DIR", "~/.local/share/wlsorter")).expanduser()
    config_path = data_dir / "config.json"
    if not config_path.is_file():
        return {}
    try:
        data = json.loads(config_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return data if isinstance(data, dict) else {}


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="wlsorter-sync")
    parser.add_argument("direction", choices=("pull", "push"))
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
        datefmt="%Y-%m-%dT%H:%M:%S%z",
    )
    config = _load_sync_config()
    sync_cfg = config.get("sync") if isinstance(config.get("sync"), dict) else {}
    project_root = Path(__file__).resolve().parents[3]
    root = Path(
        os.environ.get("WLSORTER_SYNC_ROOT")
        or str(config.get("sync_root") or (project_root / "YTLibrarySync"))
    ).expanduser()
    remote = os.environ.get("RCLONE_REMOTE") or str(sync_cfg.get("remote") or "gdrive")
    if "REMOTE_PATH" in os.environ:
        remote_path = os.environ["REMOTE_PATH"]
    elif "remote_path" in sync_cfg and sync_cfg["remote_path"] is not None:
        remote_path = str(sync_cfg["remote_path"])
    else:
        remote_path = "YTLibrary"
    raw_folder_id = os.environ.get("RCLONE_DRIVE_ROOT_FOLDER_ID")
    if raw_folder_id is None and sync_cfg.get("drive_root_folder_id"):
        raw_folder_id = str(sync_cfg["drive_root_folder_id"])
    drive_root_folder_id = raw_folder_id.strip() if raw_folder_id and raw_folder_id.strip() else None
    device_id = os.environ.get("WLSORTER_DEVICE_ID") or str(config.get("device_id") or "pc-worker")
    try:
        transport = RcloneTransport(
            executable=os.environ.get("RCLONE_BIN", "rclone"),
            remote=remote,
            remote_path=remote_path,
            sync_root=root,
            device_id=device_id,
            drive_root_folder_id=drive_root_folder_id,
        )
        getattr(transport, args.direction)(dry_run=args.dry_run)
    except (OSError, ValueError, TransportError) as error:
        logger.error("%s", error)
        return 2
    logger.info("%s completed%s", args.direction, " (dry-run)" if args.dry_run else "")
    return 0


if __name__ == "__main__":
    sys.exit(main())
