.PHONY: test lint format

test:
	python3 -m pytest

lint:
	python3 -m ruff check .

format:
	python3 -m ruff format .
