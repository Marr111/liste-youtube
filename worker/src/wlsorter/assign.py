"""Automatic and weighted-neighbor assignment of unsorted videos."""

from __future__ import annotations

from collections import defaultdict
from collections.abc import Mapping, Sequence
from typing import Any

from .cluster import cosine_similarity
from .db import StateStore
from .embed.core import (
    Embedder,
    current_embedding_vectors,
    embed_missing,
    normalize_vector,
)
from .hlc import HybridClock
from .journal import make_operation, read_journals, write_segment


def build_centroids(
    lists: Sequence[Mapping[str, Any]],
    video_states: Sequence[Mapping[str, Any]],
    vectors: Mapping[str, Sequence[float]],
    description_vectors: Mapping[str, Sequence[float]],
    *,
    minimum_manual_examples: int = 5,
    description_weight: float = 0.0,
) -> tuple[dict[str, list[float]], list[tuple[str, str, Sequence[float]]]]:
    if minimum_manual_examples < 1:
        raise ValueError("minimum_manual_examples must be at least one")
    if not 0.0 <= description_weight <= 1.0:
        raise ValueError("description_weight must be between 0 and 1")
    available_lists = {
        str(record["id"]): record["fields"]
        for record in lists
        if not record["fields"].get("deleted") and not record["fields"].get("archived")
    }
    manual_vectors: dict[str, list[Sequence[float]]] = defaultdict(list)
    labeled_seeds = []
    for record in video_states:
        fields = record["fields"]
        video_id = str(record["id"])
        list_id = fields.get("list_id")
        if (
            fields.get("source") == "manual"
            and isinstance(list_id, str)
            and list_id in available_lists
            and video_id in vectors
        ):
            manual_vectors[list_id].append(vectors[video_id])
            labeled_seeds.append((video_id, list_id, vectors[video_id]))

    centroids = {}
    for list_id, fields in available_lists.items():
        examples = manual_vectors.get(list_id, [])
        if len(examples) >= minimum_manual_examples:
            centroid = normalize_vector(
                [
                    sum(vector[index] for vector in examples) / len(examples)
                    for index in range(len(examples[0]))
                ]
            )
            if description_weight > 0.0 and list_id in description_vectors:
                description_vector = normalize_vector(description_vectors[list_id])
                if len(description_vector) != len(centroid):
                    raise ValueError("embedding dimensions do not match")
                centroid = normalize_vector(
                    [
                        (1.0 - description_weight) * manual_value
                        + description_weight * desc_value
                        for manual_value, desc_value in zip(
                            centroid, description_vector, strict=True
                        )
                    ]
                )
            centroids[list_id] = centroid
        elif list_id in description_vectors:
            centroids[list_id] = normalize_vector(description_vectors[list_id])
    return centroids, labeled_seeds


def centroid_scores(
    vector: Sequence[float], centroids: Mapping[str, Sequence[float]]
) -> list[tuple[str, float]]:
    return sorted(
        (
            (list_id, cosine_similarity(vector, centroid))
            for list_id, centroid in centroids.items()
        ),
        key=lambda item: (-item[1], item[0]),
    )


def weighted_knn_scores(
    vector: Sequence[float],
    seeds: Sequence[tuple[str, str, Sequence[float]]],
    *,
    neighbors: int = 5,
) -> list[tuple[str, float]]:
    if neighbors < 1:
        raise ValueError("neighbors must be positive")
    nearest = sorted(
        (
            (cosine_similarity(vector, seed_vector), list_id, video_id)
            for video_id, list_id, seed_vector in seeds
        ),
        key=lambda item: (-item[0], item[1], item[2]),
    )[:neighbors]
    if not nearest:
        return []
    weights = [(max(0.0, score) + 1e-9, list_id) for score, list_id, _ in nearest]
    total = sum(weight for weight, _ in weights)
    scores: dict[str, float] = defaultdict(float)
    for weight, list_id in weights:
        scores[list_id] += weight / total
    return sorted(scores.items(), key=lambda item: (-item[1], item[0]))


def plan_assignments(
    videos: Sequence[Mapping[str, Any]],
    video_states: Sequence[Mapping[str, Any]],
    centroids: Mapping[str, Sequence[float]],
    seeds: Sequence[tuple[str, str, Sequence[float]]],
    vectors: Mapping[str, Sequence[float]],
    *,
    threshold: float,
    margin: float,
    method: str = "centroid",
    suggestion_count: int = 3,
) -> list[dict[str, Any]]:
    if method not in {"centroid", "knn"}:
        raise ValueError("method must be centroid or knn")
    if not -1 <= threshold <= 1 or not 0 <= margin <= 2:
        raise ValueError("threshold or margin is outside its supported range")
    if not 1 <= suggestion_count <= 3:
        raise ValueError("suggestion_count must be between one and three")
    states = {str(record["id"]): record["fields"] for record in video_states}
    updates = []
    for video in videos:
        video_id = str(video["id"])
        if video_id not in vectors:
            continue
        current = states.get(video_id, {})
        if current.get("source") == "manual":
            continue
        scored = (
            centroid_scores(vectors[video_id], centroids)
            if method == "centroid"
            else weighted_knn_scores(vectors[video_id], seeds)
        )
        if not scored:
            continue
        top_list, top_score = scored[0]
        second_score = scored[1][1] if len(scored) > 1 else -1.0
        chosen = top_list if top_score >= threshold and top_score - second_score >= margin else None
        suggestions = [
            {"list_id": list_id, "score": score}
            for list_id, score in scored[:suggestion_count]
        ]
        fields = {
            "list_id": chosen,
            "source": "auto",
            "score": top_score,
            "suggestions": suggestions,
        }
        if all(current.get(key) == value for key, value in fields.items()):
            continue
        updates.append({"video_id": video_id, "fields": fields})
    return updates


def _list_prototype_text(fields: Mapping[str, Any]) -> str:
    name = str(fields.get("name") or "").strip()
    description = str(fields.get("description") or "").strip()
    if name and description and name.casefold() != description.casefold():
        return f"{name}\n{description}"
    return description or name


def assign_unclassified(
    store: StateStore,
    sync_root: str,
    device_id: str,
    embedder: Embedder,
    *,
    threshold: float = 0.45,
    margin: float = 0.08,
    minimum_manual_examples: int = 5,
    description_weight: float = 0.0,
    method: str = "centroid",
    suggestion_count: int = 3,
) -> int:
    read_journals(sync_root, store)
    embed_missing(store, embedder)
    vectors = current_embedding_vectors(store, embedder.metadata)
    lists = store.materialized_records("list")
    videos = store.materialized_records("video")
    video_states = store.materialized_records("video_state")
    descriptions = [
        (str(record["id"]), text)
        for record in lists
        if not record["fields"].get("deleted")
        and not record["fields"].get("archived")
        and (text := _list_prototype_text(record["fields"]))
    ]
    description_vectors: dict[str, Sequence[float]] = {}
    if descriptions:
        encoded = embedder.embed([description for _, description in descriptions])
        if len(encoded) != len(descriptions):
            raise ValueError("embedder returned a different number of list-description vectors")
        description_vectors = {
            list_id: normalize_vector(vector)
            for (list_id, _), vector in zip(descriptions, encoded, strict=True)
        }
    centroids, seeds = build_centroids(
        lists,
        video_states,
        vectors,
        description_vectors,
        minimum_manual_examples=minimum_manual_examples,
        description_weight=description_weight,
    )
    updates = plan_assignments(
        videos,
        video_states,
        centroids,
        seeds,
        vectors,
        threshold=threshold,
        margin=margin,
        method=method,
        suggestion_count=suggestion_count,
    )
    if not updates:
        return 0
    clock = HybridClock(device_id, store.latest_clock(device_id))
    observed = store.latest_clock()
    operations = [
        make_operation(
            device_id=device_id,
            hlc=str(clock.tick(observed=[observed] if observed else [])),
            entity="video_state",
            entity_id=update["video_id"],
            fields=update["fields"],
        )
        for update in updates
    ]
    write_segment(sync_root, device_id, operations)
    return store.apply_operations(operations)
