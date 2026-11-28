"""SQLite-backed local journal projection."""

from __future__ import annotations

from collections.abc import Iterable, Mapping
import json
import logging
from pathlib import Path
import sqlite3
from typing import Any

from .hlc import HybridLogicalClock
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
CREATE TABLE IF NOT EXISTS enrichment_jobs (
    video_id TEXT PRIMARY KEY,
    status TEXT NOT NULL DEFAULT 'pending',
    attempts INTEGER NOT NULL DEFAULT 0,
    error_code TEXT,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS embeddings (
    video_id TEXT PRIMARY KEY,
    model_id TEXT NOT NULL,
    dim INTEGER NOT NULL,
    prompt_format TEXT NOT NULL,
    text_hash TEXT NOT NULL,
    vector_json TEXT NOT NULL,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS proposals (
    signature TEXT PRIMARY KEY,
    payload_json TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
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
                if operation["e"] == "video":
                    connection.execute(
                        """
                        INSERT OR IGNORE INTO enrichment_jobs(video_id)
                        VALUES (?)
                        """,
                        (operation["id"],),
                    )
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

    def known_video_ids(self) -> set[str]:
        rows = self.connection.execute(
            "SELECT entity_id FROM materialized WHERE entity = 'video'"
        ).fetchall()
        return {str(row[0]) for row in rows}

    def latest_clock(self, device_id: str | None = None) -> HybridLogicalClock | None:
        clocks = self.connection.execute(
            "SELECT payload FROM operations LEFT JOIN collisions USING (op) WHERE collisions.op IS NULL"
        ).fetchall()
        latest = max(
            (
                clock
                for item in clocks
                if (clock := HybridLogicalClock.parse(json.loads(item["payload"])["hlc"])).device_id
                == device_id
                or device_id is None
            ),
            default=None,
        )
        return latest

    def collision_count(self) -> int:
        return int(self.connection.execute("SELECT COUNT(*) FROM collisions").fetchone()[0])

    def entity_counts(self) -> dict[str, int]:
        rows = self.connection.execute(
            """
            SELECT m.entity, COUNT(*) AS count
            FROM materialized AS m
            LEFT JOIN materialized AS s
              ON m.entity = 'video'
             AND s.entity = 'video_state'
             AND s.entity_id = m.entity_id
            WHERE (
                m.entity != 'video'
                OR COALESCE(json_extract(s.fields_json, '$.deleted'), 0) = 0
            )
              AND (
                m.entity != 'video_state'
                OR COALESCE(json_extract(m.fields_json, '$.deleted'), 0) = 0
            )
            GROUP BY m.entity
            """
        ).fetchall()
        return {row["entity"]: int(row["count"]) for row in rows}

    def pending_enrichment(self, limit: int, max_attempts: int) -> list[dict[str, Any]]:
        rows = self.connection.execute(
            """
            SELECT j.video_id, j.status, j.attempts
            FROM enrichment_jobs AS j
            LEFT JOIN materialized AS s
              ON s.entity = 'video_state' AND s.entity_id = j.video_id
            WHERE j.status IN ('pending', 'in_progress', 'failed')
              AND j.attempts < ?
              AND COALESCE(json_extract(s.fields_json, '$.deleted'), 0) = 0
            ORDER BY j.updated_at, j.video_id LIMIT ?
            """,
            (max_attempts, limit),
        ).fetchall()
        return [
            {"video_id": row["video_id"], "status": row["status"], "attempts": row["attempts"]}
            for row in rows
        ]

    def start_enrichment(self, video_id: str) -> None:
        with self.connection:
            self.connection.execute(
                """
                UPDATE enrichment_jobs SET status = 'in_progress',
                    attempts = attempts + 1, error_code = NULL,
                    updated_at = CURRENT_TIMESTAMP
                WHERE video_id = ?
                """,
                (video_id,),
            )

    def finish_enrichment(self, video_id: str) -> None:
        with self.connection:
            self.connection.execute(
                """
                UPDATE enrichment_jobs SET status = 'done',
                    error_code = NULL, updated_at = CURRENT_TIMESTAMP
                WHERE video_id = ?
                """,
                (video_id,),
            )

    def fail_enrichment(self, video_id: str, error_code: str) -> None:
        with self.connection:
            self.connection.execute(
                """
                UPDATE enrichment_jobs SET status = 'failed',
                    error_code = ?, updated_at = CURRENT_TIMESTAMP
                WHERE video_id = ?
                """,
                (error_code[:80], video_id),
            )

    def defer_enrichment(self, video_id: str) -> None:
        with self.connection:
            self.connection.execute(
                """
                UPDATE enrichment_jobs SET status = 'pending',
                    attempts = CASE WHEN attempts > 0 THEN attempts - 1 ELSE 0 END,
                    updated_at = CURRENT_TIMESTAMP
                WHERE video_id = ?
                """,
                (video_id,),
            )

    def recover_interrupted_enrichment(self) -> None:
        with self.connection:
            self.connection.execute(
                """
                UPDATE enrichment_jobs SET status = 'pending',
                    attempts = CASE WHEN attempts > 0 THEN attempts - 1 ELSE 0 END,
                    updated_at = CURRENT_TIMESTAMP
                WHERE status = 'in_progress'
                """
            )

    def enrichment_counts(self) -> dict[str, int]:
        rows = self.connection.execute(
            """
            SELECT j.status, COUNT(*) AS count
            FROM enrichment_jobs AS j
            LEFT JOIN materialized AS s
              ON s.entity = 'video_state' AND s.entity_id = j.video_id
            WHERE COALESCE(json_extract(s.fields_json, '$.deleted'), 0) = 0
            GROUP BY j.status
            """
        ).fetchall()
        return {str(row["status"]): int(row["count"]) for row in rows}

    def video_fields(self, video_id: str) -> dict[str, Any]:
        row = self.connection.execute(
            "SELECT fields_json FROM materialized WHERE entity = 'video' AND entity_id = ?",
            (video_id,),
        ).fetchone()
        return json.loads(row["fields_json"]) if row else {}

    def materialized_records(
        self, entity: str, *, include_deleted: bool = False
    ) -> list[dict[str, Any]]:
        if not include_deleted and entity == "video":
            rows = self.connection.execute(
                """
                SELECT m.entity, m.entity_id, m.fields_json
                FROM materialized AS m
                LEFT JOIN materialized AS s
                  ON s.entity = 'video_state' AND s.entity_id = m.entity_id
                WHERE m.entity = 'video'
                  AND COALESCE(json_extract(s.fields_json, '$.deleted'), 0) = 0
                ORDER BY m.entity_id
                """
            ).fetchall()
        elif not include_deleted and entity == "video_state":
            rows = self.connection.execute(
                """
                SELECT entity, entity_id, fields_json
                FROM materialized
                WHERE entity = 'video_state'
                  AND COALESCE(json_extract(fields_json, '$.deleted'), 0) = 0
                ORDER BY entity_id
                """
            ).fetchall()
        else:
            rows = self.connection.execute(
                """
                SELECT entity, entity_id, fields_json FROM materialized
                WHERE entity = ? ORDER BY entity_id
                """,
                (entity,),
            ).fetchall()
        return [
            {"entity": row["entity"], "id": row["entity_id"], "fields": json.loads(row["fields_json"])}
            for row in rows
        ]

    def get_embedding(self, video_id: str) -> dict[str, Any] | None:
        row = self.connection.execute(
            """
            SELECT model_id, dim, prompt_format, text_hash, vector_json
            FROM embeddings WHERE video_id = ?
            """,
            (video_id,),
        ).fetchone()
        if row is None:
            return None
        return {
            "model_id": row["model_id"],
            "dim": int(row["dim"]),
            "prompt_format": row["prompt_format"],
            "text_hash": row["text_hash"],
            "vector": json.loads(row["vector_json"]),
        }

    def save_embeddings(self, entries: Iterable[Mapping[str, Any]]) -> None:
        with self.connection:
            self.connection.executemany(
                """
                INSERT INTO embeddings(
                    video_id, model_id, dim, prompt_format, text_hash, vector_json
                ) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(video_id) DO UPDATE SET
                    model_id = excluded.model_id,
                    dim = excluded.dim,
                    prompt_format = excluded.prompt_format,
                    text_hash = excluded.text_hash,
                    vector_json = excluded.vector_json,
                    updated_at = CURRENT_TIMESTAMP
                """,
                [
                    (
                        entry["video_id"],
                        entry["model_id"],
                        entry["dim"],
                        entry["prompt_format"],
                        entry["text_hash"],
                        canonical_json(entry["vector"]),
                    )
                    for entry in entries
                ],
            )

    def embedding_vectors(self) -> dict[str, list[float]]:
        rows = self.connection.execute(
            "SELECT video_id, vector_json FROM embeddings"
        ).fetchall()
        return {
            str(row["video_id"]): [float(value) for value in json.loads(row["vector_json"])]
            for row in rows
        }

    def save_proposals(self, proposals: Iterable[Mapping[str, Any]]) -> None:
        with self.connection:
            self.connection.executemany(
                """
                INSERT INTO proposals(signature, payload_json) VALUES (?, ?)
                ON CONFLICT(signature) DO UPDATE SET payload_json = excluded.payload_json
                WHERE proposals.status = 'pending'
                """,
                [
                    (proposal["signature"], canonical_json(dict(proposal)))
                    for proposal in proposals
                ],
            )

    def pending_proposals(self) -> list[dict[str, Any]]:
        rows = self.connection.execute(
            "SELECT payload_json FROM proposals WHERE status = 'pending' ORDER BY signature"
        ).fetchall()
        return [json.loads(row["payload_json"]) for row in rows]

    def search_videos(self, query: str) -> list[str]:
        if not query.strip():
            return []
        if self.fts_available:
            phrase = '"' + query.replace('"', '""') + '"'
            rows = self.connection.execute(
                """
                SELECT video_fts.video_id
                FROM video_fts
                LEFT JOIN materialized AS s
                  ON s.entity = 'video_state' AND s.entity_id = video_fts.video_id
                WHERE video_fts MATCH ?
                  AND COALESCE(json_extract(s.fields_json, '$.deleted'), 0) = 0
                ORDER BY video_fts.video_id
                """,
                (phrase,),
            ).fetchall()
        else:
            rows = self.connection.execute(
                """
                SELECT v.entity_id
                FROM materialized AS v
                LEFT JOIN materialized AS s
                  ON s.entity = 'video_state' AND s.entity_id = v.entity_id
                WHERE v.entity = 'video'
                  AND lower(v.fields_json) LIKE ?
                  AND COALESCE(json_extract(s.fields_json, '$.deleted'), 0) = 0
                ORDER BY v.entity_id
                """,
                (f"%{query.lower()}%",),
            ).fetchall()
        return [row[0] for row in rows]

