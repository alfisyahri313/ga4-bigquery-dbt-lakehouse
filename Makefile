.PHONY: setup lint build test docs clean

setup:
	python -m pip install --upgrade pip
	pip install -r requirements.txt
	dbt deps

lint:
	sqlfluff lint models/ macros/ tests/ snapshots/
	dbt parse

build:
	dbt build

test:
	dbt test

docs:
	dbt docs generate
	dbt docs serve --port 8080

clean:
	dbt clean
