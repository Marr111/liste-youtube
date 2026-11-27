"""Validation and deterministic materialized-state merge."""

from __future__ import annotations

from collections.abc import Mapping
import hashlib
import json
import math
import re
from typing import Any

from .hlc import HybridLogicalClock

_ULID = re.compile(r"^[0-7][0-9A-HJKMNP-TV-Z]{25}$")
_VIDEO_ID = re.compile(r"^[A-Za-z0-9_-]{11}$")
_DEVICE_ID = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
_ASSIGNMENT_FIELDS = {"list_id", "source", "score", "suggestions"}
_ALLOWED_ENTITIES = {"video", "list", "video_state", "proposal"}
_PROPOSAL_STATUSES = {"pending", "accepted", "dismissed"}


class OperationError(ValueError):
    """An operation does not conform to the v1 journal contract."""


def canonical_json(value: Any) -> str:
    try:
        return json.dumps(
            value,
            ensure_ascii=False,
            sort_keys=True,
            separators=(",", ":"),
            allow_nan=False,
        )
    except (TypeError, ValueError) as error:
        raise OperationError(f"value is not canonical JSON: {error}") from error


def canonical_bytes(value: Any) -> bytes:
    return (canonical_json(value) + "\n").encode("utf-8")


def operation_digest(operation: Mapping[str, Any]) -> str:
    return hashlib.sha256(canonical_bytes(operation)).hexdigest()


def _validate_json_value(value: Any, path: str = "f") -> None:
    if isinstance(value, float) and not math.isfinite(value):
        raise OperationError(f"{path} contains a non-finite number")
    if isinstance(value, dict):
        for key, child in value.items():
            if not isinstance(key, str):
                raise OperationError(f"{path} contains a non-string key")
            _validate_json_value(child, f"{path}.{key}")
    elif isinstance(value, list):
        for index, child in enumerate(value):
            _validate_json_value(child, f"{path}[{index}]")
    elif value is not None and not isinstance(value, (str, int, float, bool)):
        raise OperationError(f"{path} contains unsupported value {type(value).__name__}")


def validate_operation(value: Any) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise OperationError("operation must be a JSON object")
    required = {"v", "op", "dev", "hlc", "e", "id", "f"}
    if not required <= value.keys():
        raise OperationError(f"missing operation fields: {sorted(required - value.keys())}")
    if set(value) != required:
        raise OperationError(f"unexpected operation fields: {sorted(set(value) - required)}")
    version = value["v"]
    if isinstance(version, bool) or not isinstance(version, int) or version < 1:
        raise OperationError("v must be a positive integer")
    if not isinstance(value["op"], str) or not _ULID.fullmatch(value["op"]):
        raise OperationError("op must be an uppercase Crockford ULID")
    if not isinstance(value["dev"], str) or not _DEVICE_ID.fullmatch(value["dev"]):
        raise OperationError("dev must be a 1–64 character ASCII device ID")
    if not isinstance(value["hlc"], str):
        raise OperationError("hlc must be a string")
    clock = HybridLogicalClock.parse(value["hlc"])
    if clock.device_id != value["dev"]:
        raise OperationError("hlc device ID must match dev")
    if value["e"] not in _ALLOWED_ENTITIES:
        raise OperationError("e must be video, list, video_state, or proposal")
    if not isinstance(value["id"], str):
        raise OperationError("id must be a string")
    id_pattern = _ULID if value["e"] in {"list", "proposal"} else _VIDEO_ID
    if not id_pattern.fullmatch(value["id"]):
        raise OperationError(f"invalid {value['e']} id")
    fields = value["f"]
    if not isinstance(fields, dict) or not fields:
        raise OperationError("f must be a non-empty object")
    _validate_json_value(fields)

    if value["e"] == "proposal":
        created_list_id = fields.get("created_list_id")
        if created_list_id is not None and (
            not isinstance(created_list_id, str) or not _ULID.fullmatch(created_list_id)
        ):
            raise OperationError("created_list_id must be a ULID or null")
        proposal_status = fields.get("status")
        if proposal_status is not None and (
            not isinstance(proposal_status, str) or proposal_status not in _PROPOSAL_STATUSES
        ):
            raise OperationError("proposal status must be pending, accepted, dismissed, or null")

    if value["e"] == "video_state" and _ASSIGNMENT_FIELDS.intersection(fields):
        if fields.get("source") not in {"manual", "auto"}:
            raise OperationError("assignment updates must include source=manual or source=auto")
        if "list_id" not in fields:
            raise OperationError("assignment updates must include list_id (which may be null)")
        list_id = fields["list_id"]
        if list_id is not None and (not isinstance(list_id, str) or not _ULID.fullmatch(list_id)):
            raise OperationError("list_id must be a ULID or null")
        score = fields.get("score")
        if score is not None and (
            isinstance(score, bool)
            or not isinstance(score, (int, float))
            or not -1 <= score <= 1
        ):
            raise OperationError("score must be a number in [-1, 1] or null")
        suggestions = fields.get("suggestions")
        if suggestions is not None:
            if not isinstance(suggestions, list) or len(suggestions) > 3:
                raise OperationError("suggestions must be a list of at most three items or null")
            for suggestion in suggestions:
                if (
                    not isinstance(suggestion, dict)
                    or set(suggestion) != {"list_id", "score"}
                    or not isinstance(suggestion["list_id"], str)
                    or not _ULID.fullmatch(suggestion["list_id"])
                    or isinstance(suggestion["score"], bool)
                    or not isinstance(suggestion["score"], (int, float))
                    or not -1 <= suggestion["score"] <= 1
                ):
                    raise OperationError("invalid suggestion item")
    return value


def assignment_value(fields: Mapping[str, Any]) -> dict[str, Any]:
    return {
        "list_id": fields["list_id"],
        "source": fields["source"],
        "score": fields.get("score") if fields["source"] == "auto" else None,
        "suggestions": fields.get("suggestions") if fields["source"] == "auto" else None,
    }


def canonical_state(registers: Mapping[tuple[str, str, str], str]) -> dict[str, Any]:
    records: dict[tuple[str, str], dict[str, Any]] = {}
    for (entity, entity_id, field), value_json in registers.items():
        fields = records.setdefault((entity, entity_id), {})
        value = json.loads(value_json)
        if field == "@assignment":
            fields.update(value)
        else:
            fields[field] = value
    return {
        "records": [
            {"entity": entity, "id": entity_id, "fields": fields}
            for (entity, entity_id), fields in sorted(records.items())
        ]
    }
