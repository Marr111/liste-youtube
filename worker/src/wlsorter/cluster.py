"""Deterministic k-means discovery and proposal generation."""

from __future__ import annotations

from collections import Counter
import hashlib
import json
import logging
import math
from pathlib import Path
import re
from collections.abc import Mapping, Sequence
from typing import Any, Protocol
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

from .db import StateStore
from .embed.core import normalize_vector
from .hlc import HybridClock
from .ids import new_ulid
from .journal import make_operation, write_segment

logger = logging.getLogger(__name__)


class _NoRedirectHandler(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, new_url):
        return None


class ClusterNamer(Protocol):
    def suggest_name(self, proposal: Mapping[str, Any]) -> str | None:
        """Return an optional short display name for a discovered cluster."""


class OllamaClusterNamer:
    """Opt-in local Ollama cluster namer restricted strictly to HTTP loopback."""

    def __init__(
        self,
        model_id: str = "llama3",
        base_url: str = "http://localhost:11434",
        timeout: float = 30.0,
    ) -> None:
        parsed = urlsplit(base_url)
        if (
            parsed.scheme != "http"
            or parsed.hostname not in {"localhost", "127.0.0.1", "::1"}
            or parsed.username
            or parsed.password
        ):
            raise ValueError("Ollama URL must be a plain HTTP loopback address")
        if not model_id.strip():
            raise ValueError("model_id must not be empty")
        self.model_id = model_id.strip()
        self.endpoint = base_url.rstrip("/") + "/api/generate"
        self.timeout = timeout

    def suggest_name(self, proposal: Mapping[str, Any]) -> str | None:
        keywords = ", ".join(str(word) for word in proposal.get("keywords", [])[:6])
        channels = ", ".join(
            str(item.get("channel_name") or "")
            for item in proposal.get("top_channels", [])[:3]
            if item.get("channel_name")
        )
        titles = "; ".join(
            str(item.get("title") or "")
            for item in proposal.get("representative_videos", [])[:5]
            if item.get("title")
        )
        prompt = (
            "Proponi un nome breve in italiano (2-4 parole, senza virgolette né spiegazioni) "
            "per una lista YouTube con queste caratteristiche.\n"
            f"Parole chiave: {keywords}\n"
            f"Canali principali: {channels}\n"
            f"Titoli rappresentativi: {titles}\n"
            "Nome lista:"
        )
        payload = json.dumps(
            {
                "model": self.model_id,
                "prompt": prompt,
                "stream": False,
            }
        ).encode("utf-8")
        request = Request(
            self.endpoint,
            data=payload,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        try:
            opener = build_opener(ProxyHandler({}), _NoRedirectHandler())
            with opener.open(request, timeout=self.timeout) as response:
                body = json.loads(response.read())
        except (OSError, json.JSONDecodeError) as error:
            logger.warning("Local Ollama cluster naming unavailable; using keywords: %s", error)
            return None
        raw = body.get("response") if isinstance(body, dict) else None
        if not isinstance(raw, str):
            return None
        first_line = raw.strip().splitlines()[0] if raw.strip() else ""
        cleaned = first_line.strip().strip('"\'`*•-: ').strip()
        cleaned = " ".join(cleaned.split())[:48]
        return cleaned or None

_TOKEN = re.compile(r"[^\W_]+", re.UNICODE)
_STOPWORDS = {
    "a", "al", "alla", "anche", "con", "da", "dei", "del", "della", "di", "e",
    "ed", "gli", "il", "in", "la", "le", "lo", "ma", "nel", "per", "su", "un",
    "una", "uno", "the", "and", "for", "from", "how", "in", "of", "on", "or",
    "the", "to", "with", "lezione", "tutorial", "progetto", "numero", "esempio",
}


def cosine_similarity(left: Sequence[float], right: Sequence[float]) -> float:
    if len(left) != len(right):
        raise ValueError("embedding dimensions do not match")
    return sum(a * b for a, b in zip(left, right, strict=True))


def _centroid(vectors: Sequence[Sequence[float]]) -> list[float]:
    if not vectors:
        raise ValueError("cannot compute centroid of an empty vector set")
    size = len(vectors[0])
    if any(len(vector) != size for vector in vectors):
        raise ValueError("embedding dimensions do not match")
    return normalize_vector(
        [sum(vector[index] for vector in vectors) for index in range(size)]
    )


def _kmeans(
    items: Sequence[tuple[str, Sequence[float]]],
    cluster_count: int,
    max_iterations: int = 50,
) -> tuple[dict[str, int], list[list[float]]]:
    if cluster_count < 1 or cluster_count > len(items):
        raise ValueError("invalid cluster count")
    identifiers = [identifier for identifier, _ in items]
    vectors = [vector for _, vector in items]
    centers = [list(vectors[0])]
    while len(centers) < cluster_count:
        farthest_index = max(
            range(len(vectors)),
            key=lambda index: (
                min(1 - cosine_similarity(vectors[index], center) for center in centers),
                identifiers[index],
            ),
        )
        if all(
            cosine_similarity(vectors[farthest_index], center) >= 1 - 1e-12
            for center in centers
        ):
            break
        centers.append(list(vectors[farthest_index]))

    labels: list[int] = []
    for _ in range(max_iterations):
        next_labels = [
            min(
                range(len(centers)),
                key=lambda index: (1 - cosine_similarity(vector, centers[index]), index),
            )
            for vector in vectors
        ]
        if next_labels == labels:
            break
        labels = next_labels
        groups = [
            [vectors[index] for index, label in enumerate(labels) if label == cluster]
            for cluster in range(len(centers))
        ]
        for cluster, group in enumerate(groups):
            if group:
                centers[cluster] = _centroid(group)
    return dict(zip(identifiers, labels, strict=True)), centers


def silhouette_score(
    items: Sequence[tuple[str, Sequence[float]]],
    labels: Mapping[str, int],
) -> float:
    distances = [
        [
            1.0 - cosine_similarity(left, right)
            for _, right in items
        ]
        for _, left in items
    ]
    return _silhouette_from_distances(items, labels, distances)


def _silhouette_from_distances(
    items: Sequence[tuple[str, Sequence[float]]],
    labels: Mapping[str, int],
    distances: Sequence[Sequence[float]],
) -> float:
    groups: dict[int, list[tuple[str, Sequence[float]]]] = {}
    indexes: dict[str, int] = {}
    for index, (identifier, vector) in enumerate(items):
        groups.setdefault(labels[identifier], []).append((identifier, vector))
        indexes[identifier] = index
    if len(groups) < 2:
        return -1.0
    scores = []
    for identifier, _ in items:
        own = groups[labels[identifier]]
        if len(own) == 1:
            scores.append(0.0)
            continue
        within = [
            distances[indexes[identifier]][indexes[other_id]]
            for other_id, _ in own
            if other_id != identifier
        ]
        average_within = sum(within) / len(within)
        average_other = min(
            sum(distances[indexes[identifier]][indexes[other_id]] for other_id, _ in group)
            / len(group)
            for label, group in groups.items()
            if label != labels[identifier]
        )
        denominator = max(average_within, average_other)
        scores.append(
            (average_other - average_within) / denominator if denominator > 0 else 0.0
        )
    return sum(scores) / len(scores)


def _keywords(texts: Sequence[str], limit: int = 5) -> list[str]:
    words = Counter(
        token
        for text in texts
        for token in (match.group(0).lower() for match in _TOKEN.finditer(text))
        if token not in _STOPWORDS and len(token) > 2 and not token.isdigit()
    )
    return [word for word, _ in sorted(words.items(), key=lambda item: (-item[1], item[0]))[:limit]]


def discover_clusters(
    videos: Sequence[Mapping[str, Any]],
    vectors: Mapping[str, Sequence[float]],
    *,
    max_clusters: int = 8,
    namer: ClusterNamer | None = None,
) -> tuple[list[dict[str, Any]], float]:
    if not 1 <= max_clusters <= 8:
        raise ValueError("max_clusters must be between one and eight")
    items = sorted(
        (
            (str(video["id"]), vectors[str(video["id"])])
            for video in videos
            if str(video["id"]) in vectors
        ),
        key=lambda item: item[0],
    )
    if not items:
        return [], 0.0
    unique_vectors = {tuple(vector) for _, vector in items}
    largest_k = min(max_clusters, len(items) - 1, len(unique_vectors))
    if largest_k < 2:
        labels = {identifier: 0 for identifier, _ in items}
        centers = [_centroid([vector for _, vector in items])]
        best_score = 0.0
    else:
        best_score = -math.inf
        labels = {}
        centers = []
        stride = max(1, math.ceil(len(items) / 250))
        score_items = items[::stride][:250]
        distances = [
            [
                1.0 - cosine_similarity(left, right)
                for _, right in score_items
            ]
            for _, left in score_items
        ]
        for cluster_count in range(2, largest_k + 1):
            candidate_labels, candidate_centers = _kmeans(items, cluster_count)
            score = _silhouette_from_distances(score_items, candidate_labels, distances)
            if score > best_score:
                labels, centers, best_score = candidate_labels, candidate_centers, score

    records_by_id = {str(video["id"]): video for video in videos}
    proposals = []
    for cluster_index in sorted(set(labels.values())):
        members = sorted(
            identifier for identifier, label in labels.items() if label == cluster_index
        )
        center = centers[cluster_index]
        member_records = [records_by_id[identifier] for identifier in members]
        titles = [str(record.get("title") or "") for record in member_records]
        keywords = _keywords(titles)
        channels = Counter(
            str(record.get("channel_name"))
            for record in member_records
            if record.get("channel_name")
        )
        representatives = sorted(
            member_records,
            key=lambda record: (
                -cosine_similarity(vectors[str(record["id"])], center),
                str(record["id"]),
            ),
        )[:5]
        signature = hashlib.sha256("\n".join(members).encode("utf-8")).hexdigest()
        proposal: dict[str, Any] = {
            "signature": signature,
            "suggested_name": " ".join(keywords[:3]).title() or f"Gruppo {cluster_index + 1}",
            "description": f"Parole chiave: {', '.join(keywords)}" if keywords else "",
            "size": len(members),
            "top_channels": [
                {"channel_name": channel, "count": count}
                for channel, count in sorted(channels.items(), key=lambda item: (-item[1], item[0]))[:5]
            ],
            "keywords": keywords,
            "representative_videos": [
                {
                    "id": str(record["id"]),
                    "title": str(record.get("title") or ""),
                    "channel_name": str(record.get("channel_name") or ""),
                }
                for record in representatives
            ],
            "video_ids": members,
        }
        if namer is not None:
            try:
                custom_name = namer.suggest_name(proposal)
            except (OSError, RuntimeError, ValueError) as error:
                logger.warning("Cluster namer failed; keeping keyword name: %s", error)
                custom_name = None
            if custom_name and custom_name.strip():
                proposal["suggested_name"] = " ".join(custom_name.split())[:48]
        proposals.append(proposal)
    proposals.sort(key=lambda proposal: (-proposal["size"], proposal["suggested_name"]))
    return proposals, best_score


def publish_proposals(
    store: StateStore,
    sync_root: Path | str,
    device_id: str,
    proposals: Sequence[Mapping[str, Any]],
) -> int:
    """Persist proposals locally and emit immutable journal operations for new clusters."""
    store.save_proposals(proposals)
    existing_signatures = {
        str(record["fields"].get("signature"))
        for record in store.materialized_records("proposal")
        if record["fields"].get("signature")
    }
    fresh = [
        proposal
        for proposal in proposals
        if str(proposal.get("signature") or "") not in existing_signatures
    ]
    if not fresh:
        return 0
    clock = HybridClock(device_id, store.latest_clock(device_id))
    observed = store.latest_clock()
    operations = []
    for proposal in fresh:
        keywords = [str(word) for word in proposal.get("keywords", [])]
        description = str(
            proposal.get("description")
            or (f"Parole chiave: {', '.join(keywords)}" if keywords else "")
        )
        operations.append(
            make_operation(
                device_id=device_id,
                hlc=str(clock.tick(observed=[observed] if observed else [])),
                entity="proposal",
                entity_id=new_ulid(),
                fields={
                    "signature": str(proposal["signature"]),
                    "suggested_name": str(proposal["suggested_name"]),
                    "description": description,
                    "size": int(proposal["size"]),
                    "keywords": keywords,
                    "top_channels": list(proposal.get("top_channels", [])),
                    "representative_videos": list(proposal.get("representative_videos", [])),
                    "video_ids": list(proposal.get("video_ids", [])),
                    "status": "pending",
                },
            )
        )
    write_segment(sync_root, device_id, operations)
    return store.apply_operations(operations)
