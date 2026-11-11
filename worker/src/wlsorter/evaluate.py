"""Leave-one-out evaluation for centroid and weighted-neighbor assignment."""

from __future__ import annotations

from collections import defaultdict
from collections.abc import Mapping, Sequence
from typing import Any

from .assign import centroid_scores, weighted_knn_scores
from .embed.core import normalize_vector


def _centroid_scores_without(
    query: Sequence[float],
    excluded_video_id: str,
    manual_rows: Sequence[tuple[str, str, Sequence[float]]],
) -> list[tuple[str, float]]:
    grouped: dict[str, list[Sequence[float]]] = defaultdict(list)
    for video_id, list_id, vector in manual_rows:
        if video_id != excluded_video_id:
            grouped[list_id].append(vector)
    centroids = {
        list_id: normalize_vector(
            [
                sum(vector[index] for vector in vectors) / len(vectors)
                for index in range(len(vectors[0]))
            ]
        )
        for list_id, vectors in grouped.items()
    }
    return centroid_scores(query, centroids)


def evaluate_manual_assignments(
    video_states: Sequence[Mapping[str, Any]],
    vectors: Mapping[str, Sequence[float]],
    *,
    thresholds: Sequence[float] = (0.25, 0.35, 0.45, 0.55, 0.65),
    margins: Sequence[float] = (0.0, 0.05, 0.10, 0.15),
    minimum_examples: int = 5,
) -> dict[str, Any]:
    manual_rows = []
    for record in video_states:
        video_id = str(record["id"])
        fields = record["fields"]
        list_id = fields.get("list_id")
        if (
            fields.get("source") == "manual"
            and isinstance(list_id, str)
            and video_id in vectors
        ):
            manual_rows.append((video_id, list_id, vectors[video_id]))
    manual_list_count = len({list_id for _, list_id, _ in manual_rows})
    if len(manual_rows) < minimum_examples or manual_list_count < 2:
        return {
            "enough_data": False,
            "manual_examples": len(manual_rows),
            "manual_lists": manual_list_count,
            "minimum_examples": minimum_examples,
            "reason": (
                "need multiple manually labeled lists"
                if manual_list_count < 2
                else "not enough manually labeled examples"
            ),
            "metrics": [],
            "recommendation": None,
        }

    metrics = []
    for method in ("centroid", "knn"):
        predictions = {}
        for video_id, _, vector in manual_rows:
            if method == "centroid":
                scores = _centroid_scores_without(vector, video_id, manual_rows)
            else:
                seeds = [
                    (other_id, list_id, other_vector)
                    for other_id, list_id, other_vector in manual_rows
                    if other_id != video_id
                ]
                scores = weighted_knn_scores(vector, seeds)
            predictions[video_id] = scores

        for threshold in thresholds:
            for margin in margins:
                covered = 0
                correct = 0
                for video_id, expected_list, _ in manual_rows:
                    scores = predictions[video_id]
                    if not scores:
                        continue
                    top_list, top_score = scores[0]
                    second_score = scores[1][1] if len(scores) > 1 else -1.0
                    if top_score >= threshold and top_score - second_score >= margin:
                        covered += 1
                        correct += int(top_list == expected_list)
                metrics.append(
                    {
                        "method": method,
                        "threshold": threshold,
                        "margin": margin,
                        "accuracy": correct / covered if covered else 0.0,
                        "coverage": covered / len(manual_rows),
                        "covered": covered,
                        "examples": len(manual_rows),
                    }
                )
    eligible = [metric for metric in metrics if metric["covered"]]
    recommendation = (
        max(
            eligible,
            key=lambda item: (
                item["accuracy"],
                item["coverage"],
                item["method"] == "centroid",
            ),
        )
        if eligible
        else None
    )
    return {
        "enough_data": True,
        "manual_examples": len(manual_rows),
        "manual_lists": manual_list_count,
        "minimum_examples": minimum_examples,
        "metrics": metrics,
        "recommendation": recommendation,
    }
