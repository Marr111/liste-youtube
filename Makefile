.PHONY: test lint format

test:
	PYTHONPATH=worker/src python3 -m pytest worker/tests

lint:
	python3 -m compileall -q worker/src worker/tests
	ruff check worker/src worker/tests

format:
	ruff format worker/src worker/tests
