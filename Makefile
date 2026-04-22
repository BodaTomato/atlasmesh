.PHONY: help install test lint format demo clean serve

PY ?= python3

help:
	@echo "AtlasMesh development targets:"
	@echo "  make install   - install the package in editable mode with dev extras"
	@echo "  make test      - run the pytest suite"
	@echo "  make lint      - run ruff"
	@echo "  make format    - auto-format via ruff"
	@echo "  make demo      - run a simulator demo"
	@echo "  make serve     - run the local control-plane API"
	@echo "  make clean     - remove build artefacts and caches"

install:
	$(PY) -m pip install -e ".[dev]"

test:
	PYTHONPATH=. $(PY) -m pytest -q

lint:
	$(PY) -m ruff check atlasmesh tests || true

format:
	$(PY) -m ruff format atlasmesh tests || true

demo:
	PYTHONPATH=. $(PY) -m atlasmesh.cli sim demo --nodes 4 --bearer wifi --messages 3

serve:
	PYTHONPATH=. $(PY) -m atlasmesh.cli serve

clean:
	rm -rf .pytest_cache .mypy_cache .ruff_cache build dist *.egg-info
	find . -name __pycache__ -type d -exec rm -rf {} +
