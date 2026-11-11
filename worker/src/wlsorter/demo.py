"""Deterministic synthetic videos for offline demos and tests."""

from __future__ import annotations

from collections.abc import Iterator

TOPICS = {
    "PRG": {
        "name": "programmazione",
        "channel": "Officina Python",
        "titles": (
            "Python: funzioni e moduli",
            "Programmare una piccola API",
            "Algoritmi e strutture dati",
            "Debugging di un'applicazione",
            "Database e query SQL",
        ),
    },
    "ELT": {
        "name": "elettronica",
        "channel": "Banco Elettronico",
        "titles": (
            "Circuiti e legge di Ohm",
            "Arduino: sensori e misure",
            "Progettare un amplificatore",
            "Microcontrollori e segnali",
            "Alimentatori e componenti",
        ),
    },
    "CUC": {
        "name": "cucina",
        "channel": "Ricette di casa",
        "titles": (
            "Pane fatto in casa",
            "Cucinare pasta fresca",
            "Ricetta di verdure di stagione",
            "Dolci e impasti semplici",
            "Tecniche per una salsa",
        ),
    },
    "MUS": {
        "name": "musica",
        "channel": "Studio Musicale",
        "titles": (
            "Armonia e accordi di chitarra",
            "Ritmo e batteria per principianti",
            "Registrare una traccia musicale",
            "Pianoforte: esercizi e scale",
            "Produzione audio e mixaggio",
        ),
    },
    "FIT": {
        "name": "fitness",
        "channel": "Movimento Quotidiano",
        "titles": (
            "Allenamento di forza a casa",
            "Mobilità e stretching",
            "Programma di corsa graduale",
            "Esercizi per postura e schiena",
            "Fitness e recupero muscolare",
        ),
    },
}


def synthetic_videos(per_topic: int = 50) -> Iterator[dict[str, object]]:
    if per_topic < 1:
        raise ValueError("per_topic must be positive")
    for prefix, topic in TOPICS.items():
        titles = topic["titles"]
        for index in range(per_topic):
            title = titles[index % len(titles)]
            yield {
                "id": f"{prefix}{index:08d}",
                "title": f"{title} - lezione {index + 1}",
                "channel_name": topic["channel"],
                "description_snippet": (
                    f"Materiale didattico su {topic['name']}, progetto e tutorial. "
                    f"Esempio sintetico numero {index + 1}."
                ),
                "status": "available",
                "duration_s": 600 + (index % 90),
                "wl_position": index + 1,
                "is_short": False,
            }
