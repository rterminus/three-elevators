PYTHON ?= python

.PHONY: analyze test test-unit

analyze:
	$(PYTHON) sim/run.py analyze

test:
	$(PYTHON) sim/run.py test $(if $(CASE),--scenario $(CASE))

test-unit:
	$(PYTHON) sim/run.py test-unit
