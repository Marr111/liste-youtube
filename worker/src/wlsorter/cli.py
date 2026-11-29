"""Command-line entry point for offline worker operations."""

from __future__ import annotations

import argparse
import json
import logging
import os
from pathlib import Path
import platform
import sys
from typing import Sequence
from datetime import datetime, timezone

from .config import default_config, write_config_if_missing
from .db import StateStore
from .doctor import diagnose
from .journal import read_journals
from .state import canonical_json
from .ingest.service import import_video_entries
from .ingest.enrichment import enrich_pending
from .ingest.takeout import load_takeout_ids
from .ingest.urls import extract_video_ids
from .ingest.ytdlp import extract_video_metadata, extract_watch_later
from .assign import assign_unclassified
from .cluster import OllamaClusterNamer, discover_clusters, publish_proposals
from .embed.core import (
    Embedder,
    EmbeddingBackendError,
    current_embedding_vectors,
    embed_missing,
    make_embedder,
)
from .evaluate import evaluate_manual_assignments

logger = logging.getLogger("wlsorter")


def _validate_local_paths(database: Path, sync_root: Path) -> None:
    project_root = Path(__file__).resolve().parents[3]
    resolved_sync_root = sync_root.resolve()
    resolved_database = database.resolve()
    if resolved_sync_root == project_root or project_root.is_relative_to(resolved_sync_root):
        raise ValueError("SYNC_ROOT must not be the project repository or its parent")
    if resolved_database.is_relative_to(project_root):
        raise ValueError("SQLite database must be outside the project repository")
    if resolved_database.is_relative_to(resolved_sync_root):
        raise ValueError("SQLite database must be outside SYNC_ROOT")


def _paths(args: argparse.Namespace) -> tuple[Path, Path, Path]:
    data_dir = Path(args.data_dir).expanduser()
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    database = Path(args.database).expanduser() if args.database else Path(config["database"]).expanduser()
    sync_root = Path(args.sync_root).expanduser() if args.sync_root else Path(config["sync_root"]).expanduser()
    _validate_local_paths(database, sync_root)
    return data_dir, database, sync_root


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="wlsorter")
    parser.add_argument("--data-dir", default=os.environ.get("WLSORTER_DATA_DIR", "~/.local/share/wlsorter"))
    parser.add_argument("--database", default=os.environ.get("WLSORTER_DATABASE"))
    parser.add_argument("--sync-root", default=os.environ.get("WLSORTER_SYNC_ROOT"))
    subparsers = parser.add_subparsers(dest="command", required=True)
    subparsers.add_parser("init", help="create local config/database and sync folders")
    subparsers.add_parser("status", help="show local database and journal statistics")
    export_parser = subparsers.add_parser("export", help="write the current canonical state")
    export_parser.add_argument("--output", help="output path; defaults to stdout")
    sync_parser = subparsers.add_parser("read-journal", help="apply local journal files to this database")
    sync_parser.add_argument("--sync-root", dest="journal_root", help="folder to scan (offline/local)")
    subparsers.add_parser("doctor", help="check local tools and paths without contacting services")
    ingest_parser = subparsers.add_parser("ingest", help="import video IDs and metadata")
    ingest_subparsers = ingest_parser.add_subparsers(dest="ingest_source", required=True)
    watch_later_parser = ingest_subparsers.add_parser("wl", help="import YouTube Watch Later")
    watch_later_parser.add_argument(
        "--cookies-file",
        default=os.environ.get("WLSORTER_COOKIES_FILE"),
        help="user-selected yt-dlp cookie file; never copied into the project",
    )
    watch_later_parser.add_argument(
        "--cookies-from-browser",
        help="browser name for yt-dlp; explicitly reads cookies only when this command runs",
    )
    enrich_parser = subparsers.add_parser("enrich", help="complete metadata for imported videos")
    enrich_parser.add_argument("--limit", type=int, default=50)
    enrich_parser.add_argument("--min-interval", type=float, default=1.0)
    enrich_parser.add_argument("--max-attempts", type=int, default=3)
    enrich_parser.add_argument(
        "--cookies-file",
        default=os.environ.get("WLSORTER_COOKIES_FILE"),
    )
    enrich_parser.add_argument("--cookies-from-browser")
    takeout_parser = ingest_subparsers.add_parser("takeout", help="import a local Takeout CSV/JSON")
    takeout_parser.add_argument("file")
    ids_parser = ingest_subparsers.add_parser("ids", help="import YouTube IDs or URLs")
    ids_parser.add_argument("sources", nargs="*")
    ids_parser.add_argument("--file", help="read IDs/URLs from a local text file")
    embed_parser = subparsers.add_parser("embed", help="compute missing local EmbeddingGemma vectors")
    embed_parser.add_argument("--batch-size", type=int, default=32)
    assign_parser = subparsers.add_parser("assign", help="suggest or apply automatic list assignments")
    assign_parser.add_argument("--method", choices=("centroid", "knn"), default="centroid")
    assign_parser.add_argument("--threshold", type=float)
    assign_parser.add_argument("--margin", type=float)
    assign_parser.add_argument("--description-weight", type=float)
    discover_parser = subparsers.add_parser("discover", help="propose lists from embedded videos")
    discover_parser.add_argument("--max-clusters", type=int, default=8)
    discover_parser.add_argument(
        "--llm-model",
        help="opt-in local Ollama model name for cluster naming (disabled by default)",
    )
    subparsers.add_parser("evaluate", help="evaluate assignment thresholds on manual examples")
    subparsers.add_parser("run-once", help="run the configured non-interactive worker pipeline")
    return parser


def _initialize(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    config_path = data_dir / "config.json"
    config = write_config_if_missing(config_path)
    config["database"] = str(database)
    config["sync_root"] = str(sync_root)
    config_path.write_text(
        json.dumps(config, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    config_path.chmod(0o600)
    device_id = str(config.get("device_id", "pc-worker"))
    database.parent.mkdir(parents=True, exist_ok=True)
    with StateStore(database):
        pass
    device_root = sync_root / "devices" / device_id
    (device_root / "journal").mkdir(parents=True, exist_ok=True)
    metadata_path = device_root / "meta.json"
    if not metadata_path.exists():
        metadata = {
            "device_id": device_id,
            "name": config.get("device_name", device_id),
            "platform": config.get("platform", platform.system().lower()),
            "created_at": datetime.now(timezone.utc).isoformat(),
        }
        metadata_path.write_text(
            json.dumps(metadata, ensure_ascii=False, sort_keys=True) + "\n",
            encoding="utf-8",
        )
    format_path = sync_root / "format.json"
    if not format_path.exists():
        format_path.parent.mkdir(parents=True, exist_ok=True)
        format_path.write_text('{"format_version":1}\n', encoding="utf-8")
    print(f"Initialized local database: {database}")
    print(f"Device journal directory: {device_root}")
    return 0


def _status(args: argparse.Namespace) -> int:
    _, database, sync_root = _paths(args)
    if not database.exists():
        print("Database not initialized. Run: wlsorter init")
        return 1
    with StateStore(database) as store:
        counts = store.entity_counts()
        state = store.state()
        print(f"Database: {database}")
        print(f"Videos: {counts.get('video', 0)}")
        print(f"Lists: {counts.get('list', 0)}")
        print(f"Video states: {counts.get('video_state', 0)}")
        print(f"Operations: {store.seen_operation_count()}")
        print(f"Pending enrichment: {store.enrichment_counts().get('pending', 0)}")
        print(f"Embedded videos: {len(store.embedding_vectors())}")
        materialized_pending = [
            record
            for record in store.materialized_records("proposal")
            if (record["fields"].get("status") or "pending") == "pending"
            and not record["fields"].get("deleted")
        ]
        pending_count = len(materialized_pending) if materialized_pending else len(store.pending_proposals())
        print(f"Pending list proposals: {pending_count}")
        print(f"Sync root available: {'yes' if sync_root.is_dir() else 'no'}")
        print(f"Materialized records: {len(state['records'])}")
    return 0


def _export(args: argparse.Namespace) -> int:
    _, database, _ = _paths(args)
    if not database.exists():
        print("Database not initialized. Run: wlsorter init", file=sys.stderr)
        return 1
    with StateStore(database) as store:
        content = canonical_json(store.state()) + "\n"
    if args.output:
        output = Path(args.output).expanduser()
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(content, encoding="utf-8")
    else:
        print(content, end="")
    return 0


def _doctor(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    for name, result, detail in diagnose(config, database, sync_root):
        print(f"{result:14} {name}: {detail}")
    return 0


def _ingest(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    if not database.is_file():
        raise FileNotFoundError(f"database not initialized: {database}; run `wlsorter init` first")
    if not sync_root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {sync_root}; run `wlsorter init` first")
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    device_id = str(config.get("device_id", "pc-worker"))
    if args.ingest_source == "takeout":
        video_ids = load_takeout_ids(args.file)
        entries = [{"id": video_id} for video_id in video_ids]
    elif args.ingest_source == "ids":
        sources = list(args.sources)
        if args.file:
            sources.append(Path(args.file).expanduser().read_text(encoding="utf-8-sig"))
        entries = [{"id": video_id} for video_id in extract_video_ids("\n".join(sources))]
    else:
        entries = extract_watch_later(
            cookie_file=args.cookies_file,
            browser=args.cookies_from_browser,
        )

    with StateStore(database) as store:
        imported = import_video_entries(store, sync_root, device_id, entries)
    print(f"New journal operations: {imported}")
    return 0


def _enrich(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    if not database.is_file():
        raise FileNotFoundError(f"database not initialized: {database}; run `wlsorter init` first")
    if not sync_root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {sync_root}; run `wlsorter init` first")
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    device_id = str(config.get("device_id", "pc-worker"))

    def fetch(video_id: str):
        return extract_video_metadata(
            video_id,
            cookie_file=args.cookies_file,
            browser=args.cookies_from_browser,
        )

    with StateStore(database) as store:
        completed, failed = enrich_pending(
            store,
            sync_root,
            device_id,
            fetch,
            limit=args.limit,
            min_interval=args.min_interval,
            max_attempts=args.max_attempts,
        )
    print(f"Enriched: {completed}; failed: {failed}")
    return 0 if failed == 0 else 1


def _configured_embedder(data_dir: Path) -> Embedder:
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    settings = config.get("embedding", {})
    return make_embedder(
        str(settings.get("backend", "ollama")),
        str(settings.get("model_id", "embeddinggemma")),
        int(settings.get("dimension", 768)),
        str(settings.get("prompt_format", "task: clustering | query: {content}")),
        base_url=str(settings.get("ollama_url", "http://localhost:11434")),
    )


def _embed(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    if not database.is_file():
        raise FileNotFoundError(f"database not initialized: {database}; run `wlsorter init` first")
    if not sync_root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {sync_root}; run `wlsorter init` first")
    with StateStore(database) as store:
        read_journals(sync_root, store)
        embedder = _configured_embedder(data_dir)
        count = embed_missing(store, embedder, batch_size=args.batch_size)
    print(f"New embeddings: {count}")
    return 0


def _assign(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    if not database.is_file():
        raise FileNotFoundError(f"database not initialized: {database}; run `wlsorter init` first")
    if not sync_root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {sync_root}; run `wlsorter init` first")
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    settings = config.get("assignment", {})
    with StateStore(database) as store:
        embedder = _configured_embedder(data_dir)
        operations = assign_unclassified(
            store,
            str(sync_root),
            str(config.get("device_id", "pc-worker")),
            embedder,
            threshold=args.threshold if args.threshold is not None else float(settings.get("threshold", 0.24)),
            margin=args.margin if args.margin is not None else float(settings.get("margin", 0.09)),
            minimum_manual_examples=int(settings.get("minimum_manual_examples", 5)),
            description_weight=(
                args.description_weight
                if args.description_weight is not None
                else float(settings.get("description_weight", 0.75))
            ),
            method=args.method,
            suggestion_count=int(settings.get("suggestion_count", 3)),
        )
    print(f"New assignment operations: {operations}")
    return 0


def _discover(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    if not database.is_file():
        raise FileNotFoundError(f"database not initialized: {database}; run `wlsorter init` first")
    if not sync_root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {sync_root}; run `wlsorter init` first")
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    device_id = str(config.get("device_id", "pc-worker"))
    discovery_settings = config.get("discovery", {})
    namer = None
    if args.llm_model or discovery_settings.get("llm_naming", False):
        namer = OllamaClusterNamer(
            model_id=str(args.llm_model or discovery_settings.get("llm_model", "llama3")),
            base_url=str(discovery_settings.get("ollama_url", "http://localhost:11434")),
        )
    with StateStore(database) as store:
        read_journals(sync_root, store)
        embedder = _configured_embedder(data_dir)
        embed_missing(store, embedder)
        vectors = current_embedding_vectors(store, embedder.metadata)
        excluded_video_ids = {
            str(record["id"])
            for record in store.materialized_records("video_state")
            if record["fields"].get("deleted") or record["fields"].get("hidden")
        }
        videos = [
            {"id": record["id"], **record["fields"]}
            for record in store.materialized_records("video")
            if str(record["id"]) not in excluded_video_ids
            and not record["fields"].get("deleted")
        ]
        proposals, silhouette = discover_clusters(
            videos,
            vectors,
            max_clusters=args.max_clusters,
            namer=namer,
        )
        published = publish_proposals(store, sync_root, device_id, proposals)
    print(f"Proposals: {len(proposals)}; published: {published}; silhouette: {silhouette:.3f}")
    for proposal in proposals:
        print(f"- {proposal['suggested_name']}: {proposal['size']} videos")
    return 0


def _evaluate(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    if not database.is_file():
        raise FileNotFoundError(f"database not initialized: {database}; run `wlsorter init` first")
    if not sync_root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {sync_root}; run `wlsorter init` first")
    with StateStore(database) as store:
        read_journals(sync_root, store)
        embedder = _configured_embedder(data_dir)
        embed_missing(store, embedder)
        vectors = current_embedding_vectors(store, embedder.metadata)
        report = evaluate_manual_assignments(
            store.materialized_records("video_state"),
            vectors,
        )
    if not report["enough_data"]:
        print(
            f"Dati insufficienti: {report['manual_examples']} esempi manuali; "
            f"{report['manual_lists']} liste manuali; "
            f"{report['reason']}."
        )
        return 0
    print("Metodo  soglia  margine  accuratezza  copertura")
    for metric in report["metrics"]:
        print(
            f"{metric['method']:8} {metric['threshold']:.2f}    {metric['margin']:.2f}     "
            f"{metric['accuracy']:.3f}        {metric['coverage']:.3f}"
        )
    print(f"Raccomandazione: {canonical_json(report['recommendation'])}")
    return 0


def _run_once(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    if not database.is_file():
        raise FileNotFoundError(f"database not initialized: {database}; run `wlsorter init` first")
    if not sync_root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {sync_root}; run `wlsorter init` first")
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    device_id = str(config.get("device_id", "pc-worker"))
    cookie_file = os.environ.get("WLSORTER_COOKIES_FILE")
    browser = config.get("cookies_from_browser")

    with StateStore(database) as store:
        read_journals(sync_root, store)
        imported = 0
        if config.get("ingest_watch_later", False):
            entries = extract_watch_later(cookie_file=cookie_file, browser=browser)
            imported = import_video_entries(store, sync_root, device_id, entries)

        def fetch(video_id: str):
            return extract_video_metadata(
                video_id,
                cookie_file=cookie_file,
                browser=browser,
            )

        run_settings = config.get("run_once", {})
        enriched, failed = enrich_pending(
            store,
            sync_root,
            device_id,
            fetch,
            limit=int(run_settings.get("enrich_limit", 50)),
            min_interval=float(run_settings.get("enrich_min_interval", 1.0)),
            max_attempts=int(run_settings.get("enrich_max_attempts", 3)),
        )
        embedder = _configured_embedder(data_dir)
        try:
            embedded = embed_missing(store, embedder)
        except EmbeddingBackendError as error:
            logger.error("Embedding is unavailable; completed local work is preserved: %s", error)
            print(
                f"Run once incomplete: imported {imported}; enriched {enriched}; "
                f"enrichment failures {failed}; embeddings unavailable."
            )
            return 1
        assigned = assign_unclassified(
            store,
            str(sync_root),
            device_id,
            embedder,
            threshold=float(config.get("assignment", {}).get("threshold", 0.24)),
            margin=float(config.get("assignment", {}).get("margin", 0.09)),
            minimum_manual_examples=int(
                config.get("assignment", {}).get("minimum_manual_examples", 5)
            ),
            description_weight=float(
                config.get("assignment", {}).get("description_weight", 0.75)
            ),
            suggestion_count=int(config.get("assignment", {}).get("suggestion_count", 3)),
        )
    print(
        f"Run once completed: imported {imported}; enriched {enriched}; "
        f"enrichment failures {failed}; embedded {embedded}; assignment operations {assigned}."
    )
    return 1 if failed else 0


def main(argv: Sequence[str] | None = None) -> int:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s: %(message)s")
    args = _parser().parse_args(argv)
    try:
        if args.command == "init":
            return _initialize(args)
        if args.command == "status":
            return _status(args)
        if args.command == "export":
            return _export(args)
        if args.command == "doctor":
            return _doctor(args)
        if args.command == "enrich":
            return _enrich(args)
        if args.command == "embed":
            return _embed(args)
        if args.command == "assign":
            return _assign(args)
        if args.command == "discover":
            return _discover(args)
        if args.command == "evaluate":
            return _evaluate(args)
        if args.command == "run-once":
            return _run_once(args)
        if args.command == "read-journal":
            root = Path(args.journal_root).expanduser() if args.journal_root else _paths(args)[2]
            _, database, _ = _paths(args)
            with StateStore(database) as store:
                count = read_journals(root, store)
                print(f"Applied operations: {count}")
            return 0
        if args.command == "ingest":
            return _ingest(args)
    except KeyboardInterrupt:
        logger.info("Interrupted; incomplete enrichment remains resumable")
        return 130
    except (OSError, ValueError, json.JSONDecodeError, RuntimeError) as error:
        logger.error("%s", error)
        return 2
    return 2
