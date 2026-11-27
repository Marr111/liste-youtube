"""Embedding interfaces, text normalization, and local cache management."""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
import hashlib
import json
import logging
import math
import re
from typing import Protocol
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

from ..db import StateStore

logger = logging.getLogger(__name__)

DEFAULT_PROMPT_FORMAT = "task: clustering | query: {content}"
SUPPORTED_DIMENSIONS = {768, 512, 256, 128}
_LINK = re.compile(r"https?://\S+", re.I)
_TRAILING_HASHTAGS = re.compile(r"(?:\s+#[\w-]+)+\s*$", re.UNICODE)
_BOILERPLATE = re.compile(
    r"(?im)(?:^|(?<=[.!?])\s+)\s*"
    r"(?:iscriviti(?:\s+al\s+canale)?|subscribe(?:\s+to\s+my\s+channel)?)\b[^\r\n]*"
)


class EmbeddingBackendError(RuntimeError):
    """A selected local embedding backend cannot produce vectors."""


class _NoRedirectHandler(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, new_url):
        return None


@dataclass(frozen=True)
class EmbeddingMetadata:
    model_id: str
    dimension: int
    prompt_format: str


class Embedder(Protocol):
    metadata: EmbeddingMetadata

    def embed(self, texts: Sequence[str]) -> list[list[float]]:
        """Return one vector per input text."""


def normalize_vector(vector: Sequence[float], dimension: int | None = None) -> list[float]:
    values = [float(value) for value in vector]
    if dimension is not None:
        if dimension not in SUPPORTED_DIMENSIONS:
            raise ValueError(f"unsupported EmbeddingGemma dimension: {dimension}")
        if len(values) < dimension:
            raise EmbeddingBackendError(
                f"backend returned {len(values)} values, expected at least {dimension}"
            )
        values = values[:dimension]
    if not values or any(not math.isfinite(value) for value in values):
        raise EmbeddingBackendError("embedding vector is empty or non-finite")
    norm = math.sqrt(sum(value * value for value in values))
    if norm == 0:
        raise EmbeddingBackendError("embedding vector has zero magnitude")
    return [value / norm for value in values]


def clean_description(value: str) -> str:
    text = _LINK.sub("", value)
    text = _BOILERPLATE.sub("", text)
    text = _TRAILING_HASHTAGS.sub("", text)
    return " ".join(text.split())[:500]


def build_video_text(fields: Mapping[str, object]) -> str:
    sections = []
    title = fields.get("title")
    channel = fields.get("channel_name")
    description = fields.get("description_snippet")
    if isinstance(title, str) and title.strip():
        sections.append(f"Titolo: {title.strip()}")
    if isinstance(channel, str) and channel.strip():
        sections.append(f"Canale: {channel.strip()}")
    if isinstance(description, str) and description.strip():
        cleaned = clean_description(description)
        if cleaned:
            sections.append(f"Descrizione: {cleaned}")
    return "\n".join(sections)


def _text_hash(text: str, metadata: EmbeddingMetadata) -> str:
    payload = json.dumps(
        {
            "text": text,
            "model_id": metadata.model_id,
            "dimension": metadata.dimension,
            "prompt_format": metadata.prompt_format,
        },
        ensure_ascii=False,
        sort_keys=True,
        separators=(",", ":"),
    ).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


class OllamaEmbedder:
    """EmbeddingGemma through Ollama's local `/api/embed` endpoint."""

    def __init__(
        self,
        model_id: str = "embeddinggemma",
        dimension: int = 768,
        prompt_format: str = DEFAULT_PROMPT_FORMAT,
        base_url: str = "http://localhost:11434",
        timeout: float = 120.0,
    ) -> None:
        if dimension not in SUPPORTED_DIMENSIONS:
            raise ValueError(f"dimension must be one of {sorted(SUPPORTED_DIMENSIONS)}")
        parsed = urlsplit(base_url)
        if (
            parsed.scheme != "http"
            or parsed.hostname not in {"localhost", "127.0.0.1", "::1"}
            or parsed.username
            or parsed.password
        ):
            raise ValueError("Ollama URL must be a plain HTTP loopback address")
        if "{content}" not in prompt_format:
            raise ValueError("prompt_format must contain the {content} placeholder")
        self.model_id = model_id
        self.dimension = dimension
        self.prompt_format = prompt_format
        self.endpoint = base_url.rstrip("/") + "/api/embed"
        self.timeout = timeout
        self.metadata = EmbeddingMetadata(model_id, dimension, prompt_format)

    def embed(self, texts: Sequence[str]) -> list[list[float]]:
        if not texts:
            return []
        inputs = [self.prompt_format.format(content=text) for text in texts]
        payload = json.dumps(
            {
                "model": self.model_id,
                "input": inputs,
                "truncate": True,
                "dimensions": self.dimension,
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
        except OSError as error:
            raise EmbeddingBackendError(
                "Ollama is unavailable at the configured loopback address"
            ) from error
        except json.JSONDecodeError as error:
            raise EmbeddingBackendError("Ollama returned invalid JSON") from error
        vectors = body.get("embeddings") if isinstance(body, dict) else None
        if not isinstance(vectors, list) or len(vectors) != len(texts):
            raise EmbeddingBackendError("Ollama response has an unexpected embeddings shape")
        return [normalize_vector(vector, self.dimension) for vector in vectors]


class SentenceTransformerEmbedder:
    """EmbeddingGemma through the model's Sentence Transformers document prompt."""

    def __init__(
        self,
        model_id: str = "google/embeddinggemma-300m",
        dimension: int = 768,
    ) -> None:
        if dimension not in SUPPORTED_DIMENSIONS:
            raise ValueError(f"dimension must be one of {sorted(SUPPORTED_DIMENSIONS)}")
        try:
            from sentence_transformers import SentenceTransformer
        except ImportError as error:
            raise EmbeddingBackendError(
                "sentence-transformers is not installed; no model was downloaded"
            ) from error
        self.model_id = model_id
        self.dimension = dimension
        self.prompt_format = "sentence-transformers:encode_document (model default)"
        self.metadata = EmbeddingMetadata(model_id, dimension, self.prompt_format)
        self._model = SentenceTransformer(model_id, device="cpu")

    def embed(self, texts: Sequence[str]) -> list[list[float]]:
        if not texts:
            return []
        vectors = self._model.encode_document(
            list(texts),
            convert_to_numpy=True,
            normalize_embeddings=False,
            show_progress_bar=False,
        )
        return [normalize_vector(vector, self.dimension) for vector in vectors]


def make_embedder(
    backend: str,
    model_id: str,
    dimension: int,
    prompt_format: str = DEFAULT_PROMPT_FORMAT,
    base_url: str = "http://localhost:11434",
) -> Embedder:
    if backend == "ollama":
        return OllamaEmbedder(model_id, dimension, prompt_format, base_url=base_url)
    if backend == "sentence-transformers":
        return SentenceTransformerEmbedder(model_id, dimension)
    raise ValueError(f"unknown embedding backend: {backend}")


def embed_missing(
    store: StateStore,
    embedder: Embedder,
    *,
    batch_size: int = 32,
) -> int:
    if batch_size < 1:
        raise ValueError("batch_size must be at least one")
    metadata = embedder.metadata
    pending: list[tuple[str, str, str]] = []
    for record in store.materialized_records("video"):
        video_id = str(record["id"])
        text = build_video_text(record["fields"])
        if not text:
            continue
        text_hash = _text_hash(text, metadata)
        current = store.get_embedding(video_id)
        if current and all(
            current[key] == expected
            for key, expected in {
                "model_id": metadata.model_id,
                "dim": metadata.dimension,
                "prompt_format": metadata.prompt_format,
                "text_hash": text_hash,
            }.items()
        ):
            continue
        pending.append((video_id, text, text_hash))

    saved = 0
    batches = (len(pending) + batch_size - 1) // batch_size
    for batch_index, start in enumerate(range(0, len(pending), batch_size), start=1):
        batch = pending[start : start + batch_size]
        logger.info("Embedding batch %d/%d (%d videos)", batch_index, batches, len(batch))
        vectors = embedder.embed([text for _, text, _ in batch])
        if len(vectors) != len(batch):
            raise EmbeddingBackendError("embedder returned a different number of vectors than inputs")
        normalized = [normalize_vector(vector, metadata.dimension) for vector in vectors]
        store.save_embeddings(
            [
                {
                    "video_id": video_id,
                    "model_id": metadata.model_id,
                    "dim": metadata.dimension,
                    "prompt_format": metadata.prompt_format,
                    "text_hash": text_hash,
                    "vector": vector,
                }
                for (video_id, _, text_hash), vector in zip(batch, normalized, strict=True)
            ]
        )
        saved += len(batch)
    return saved


def current_embedding_vectors(
    store: StateStore, metadata: EmbeddingMetadata
) -> dict[str, list[float]]:
    vectors = {}
    for record in store.materialized_records("video"):
        video_id = str(record["id"])
        text = build_video_text(record["fields"])
        if not text:
            continue
        expected_hash = _text_hash(text, metadata)
        cached = store.get_embedding(video_id)
        if cached and all(
            cached[key] == expected
            for key, expected in {
                "model_id": metadata.model_id,
                "dim": metadata.dimension,
                "prompt_format": metadata.prompt_format,
                "text_hash": expected_hash,
            }.items()
        ):
            vectors[video_id] = normalize_vector(cached["vector"], metadata.dimension)
    return vectors
