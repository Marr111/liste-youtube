"""SQLite-backed local journal projection."""

from __future__ import annotations

from collections.abc import Iterable, Mapping
import json
import logging
from pathlib import Path
import sqlite3
from typing import Any

from .state import (
    OperationError,
    assignment_value,
    canonical_json,
    operation_digest,
    validate_operation,
)

logger = logging.getLogger(__name__)

_SCHEMA = """
CREATE TABLE IF NOT EXISTS operations (
    op TEXT PRIMARY KEY,
    payload TEXT NOT NULL,
    digest TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS collisions (
    op TEXT PRIMARY KEY
);
CREATE TABLE IF NOT EXISTS registers (
    entity TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    field TEXT NOT NULL,
    value_json TEXT NOT NULL,
    priority INTEGER NOT NULL,
    hlc TEXT NOT NULL,
    op TEXT NOT NULL,
    PRIMARY KEY (entity, entity_id, field)
);
CREATE TABLE IF NOT EXISTS materialized (
    entity TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    fields_json TEXT NOT NULL,
    PRIMARY KEY (entity, entity_id)
);
CREATE TABLE IF NOT EXISTS segments (
    path TEXT PRIMARY KEY,
    digest TEXT NOT NULL
);
"""


class StateStore:
    def __init__(self, path: Path | str) -> None:
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.connection = sqlite3.connect(self.path)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA busy_timeout = 5000")
        self.connection.executescript(_SCHEMA)
        self.fts_available = True
        try:
            self.connection.execute(
                "CREATE VIRTUAL TABLE IF NOT EXISTS video_fts "
                "USING fts5(video_id UNINDEXED, title, channel_name)"
            )
        except sqlite3.OperationalError:
            self.fts_available = False
            logger.warning("SQLite FTS5 is unavailable; search will use a substring fallback")
        self.connection.commit()

    def close(self) -> None:
        self.connection.close()

    def __enter__(self) -> StateStore:
        return self

    def __exit__(self, *_: object) -> None:
        self.close()

    def apply_operations(
        self,
        operations: Iterable[Mapping[str, Any]],
        segment: tuple[str, str] | None = None,
    ) -> int:
        """Apply validated, supported operations and optionally mark a segment."""
        supported: list[dict[str, Any]] = []
        for raw_operation in operations:
            operation = validate_operation(dict(raw_operation))
            if operation["v"] != 1:
                logger.warning(
                    "Ignoring unsupported journal version %s (op %s)",
                    operation["v"],
                    operation["op"],
                )
                continue
            supported.append(operation)

        connection = self.connection
        collision_found = False
        applied = 0
        try:
            connection.execute("BEGIN IMMEDIATE")
            if segment is not None:
                segment_path, segment_digest = segment
                previous = connection.execute(
                    "SELECT digest FROM segments WHERE path = ?", (segment_path,)
                ).fetchone()
                if previous is not None:
                    if previous["digest"] != segment_digest:
                        raise OperationError(f"sealed segment changed after import: {segment_path}")
                    connection.rollback()
                    return 0

            for operation in supported:
                op_id = operation["op"]
                if connection.execute(
                    "SELECT 1 FROM collisions WHERE op = ?", (op_id,)
                ).fetchone():
                    continue
                payload = canonical_json(operation)
                digest = operation_digest(operation)
                previous = connection.execute(
                    "SELECT digest FROM operations WHERE op = ?", (op_id,)
                ).fetchone()
                if previous is not None:
                    if previous["digest"] == digest:
                        continue
                    connection.execute("DELETE FROM operations WHERE op = ?", (op_id,))
                    connection.execute("INSERT OR IGNORE INTO collisions(op) VALUES (?)", (op_id,))
                    collision_found = True
                    logger.error("Conflicting journal payloads reuse op ID %s; ignoring both", op_id)
                    continue

                connection.execute(
                    "INSERT INTO operations(op, payload, digest) VALUES (?, ?, ?)",
                    (op_id, payload, digest),
                )
                self._apply_to_registers(operation)
                applied += 1

            if collision_found:
                self._rebuild_registers()
            if segment is not None:
                connection.execute(
                    "INSERT INTO segments(path, digest) VALUES (?, ?)", segment
                )
            connection.commit()
        except Exception:
            connection.rollback()
            raise
        return applied

    def _apply_to_registers(self, operation: Mapping[str, Any]) -> None:
        entity = str(operation["e"])
        entity_id = str(operation["id"])
        fields = operation["f"]
        assert isinstance(fields, dict)
        updates: list[tuple[str, Any, int]] = []
        assignment_fields = fields.keys() & {"list_id", "source", "score", "suggestions"}
        if entity == "video_state" and assignment_fields:
            value = assignment_value(fields)
            priority = 1 if value["source"] == "manual" else 0
            updates.append(("@assignment", value, priority))
        updates.extend(
            (field, value, 0)
            for field, value in fields.items()
            if field not in {"list_id", "source", "score", "suggestions"}
            or entity != "video_state"
        )
        for field, value, priority in updates:
            previous = self.connection.execute(
                """
                SELECT priority, hlc, op FROM registers
                WHERE entity = ? AND entity_id = ? AND field = ?
                """,
                (entity, entity_id, field),
            ).fetchone()
            rank = (priority, operation["hlc"], operation["op"])
            if previous is not None and rank <= (
                previous["priority"],
                previous["hlc"],
                previous["op"],
            ):
                continue
            self.connection.execute(
                """
                INSERT INTO registers(entity, entity_id, field, value_json, priority, hlc, op)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(entity, entity_id, field) DO UPDATE SET
                    value_json = excluded.value_json,
                    priority = excluded.priority,
                    hlc = excluded.hlc,
                    op = excluded.op
                """,
                (
                    entity,
                    entity_id,
                    field,
                    canonical_json(value),
                    priority,
                    operation["hlc"],
                    operation["op"],
                ),
            )
        self._refresh_materialized(entity, entity_id)

    def _refresh_materialized(self, entity: str, entity_id: str) -> None:
        rows = self.connection.execute(
            """
            SELECT field, value_json FROM registers
            WHERE entity = ? AND entity_id = ?
            """,
            (entity, entity_id),
        ).fetchall()
        fields: dict[str, Any] = {}
        for row in rows:
            value = json.loads(row["value_json"])
            if row["field"] == "@assignment":
                fields.update(value)
            else:
                fields[row["field"]] = value
        if fields:
            fields_json = canonical_json(fields)
            self.connection.execute(
                """
                INSERT INTO materialized(entity, entity_id, fields_json)
                VALUES (?, ?, ?)
                ON CONFLICT(entity, entity_id) DO UPDATE SET fields_json = excluded.fields_json
                """,
                (entity, entity_id, fields_json),
            )
        else:
            self.connection.execute(
                "DELETE FROM materialized WHERE entity = ? AND entity_id = ?",
                (entity, entity_id),
            )
        if entity == "video" and self.fts_available:
            self.connection.execute("DELETE FROM video_fts WHERE video_id = ?", (entity_id,))
            if fields:
                self.connection.execute(
                    "INSERT INTO video_fts(video_id, title, channel_name) VALUES (?, ?, ?)",
                    (
                        entity_id,
                        str(fields.get("title") or ""),
                        str(fields.get("channel_name") or ""),
                    ),
                )

    def _rebuild_registers(self) -> None:
        self.connection.execute("DELETE FROM registers")
        self.connection.execute("DELETE FROM materialized")
        if self.fts_available:
            self.connection.execute("DELETE FROM video_fts")
        rows = self.connection.execute(
            "SELECT payload FROM operations ORDER BY op"
        ).fetchall()
        for row in rows:
            self._apply_to_registers(json.loads(row["payload"]))

    def state(self) -> dict[str, Any]:
        rows = self.connection.execute(
            "SELECT entity, entity_id, fields_json FROM materialized ORDER BY entity, entity_id"
        ).fetchall()
        return {
            "records": [
                {
                    "entity": row["entity"],
                    "id": row["entity_id"],
                    "fields": json.loads(row["fields_json"]),
                }
                for row in rows
            ]
        }

    def seen_operation_count(self) -> int:
        return int(self.connection.execute("SELECT COUNT(*) FROM operations").fetchone()[0])

    def collision_count(self) -> int:
        return int(self.connection.execute("SELECT COUNT(*) FROM collisions").fetchone()[0])

    def entity_counts(self) -> dict[str, int]:
        rows = self.connection.execute(
            "SELECT entity, COUNT(*) AS count FROM materialized GROUP BY entity"
        ).fetchall()
        return {row["entity"]: int(row["count"]) for row in rows}

    def search_videos(self, query: str) -> list[str]:
        if not query.strip():
            return []
        if self.fts_available:
            phrase = '"' + query.replace('"', '""') + '"'
            rows = self.connection.execute(
                "SELECT video_id FROM video_fts WHERE video_fts MATCH ? ORDER BY video_id",
                (phrase,),
            ).fetchall()
        else:
            rows = self.connection.execute(
                """
                SELECT entity_id FROM materialized
                WHERE entity = 'video' AND lower(fields_json) LIKE ?
                ORDER BY entity_id
                """,
                (f"%{query.lower()}%",),
            ).fetchall()
        return [row[0] for row in rows]

