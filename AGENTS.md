# AGENTS.md

Guidance for AI coding agents working in `ga4-bigquery-dbt-lakehouse`.

## Repository Overview

- **Stack:** dbt Core (`>=1.7,<2.0`), BigQuery (`dbt-bigquery`), SQLFluff (`bigquery` dialect + `dbt` templater), `dbt-labs/dbt_utils`.
- **Data source:** `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*` (static snapshot covering `2020-11-01` through `2021-01-31`, `US` multi-region) plus synthetic lookup `seeds/crm_campaigns.csv`.
- **Layers:**
  - `models/staging/` — views (`+schema: staging`); shard-pruned GA4 flattening and normalized CRM seed wrapper.
  - `models/intermediate/` — views (`+schema: intermediate`); event dedup, sessionization, funnel flags, and point-in-time (`as-of`) SCD2 attribution join.
  - `models/marts/` — star schema (`+schema: marts`); incremental `merge` facts (`fct_events`, `fct_sessions`, `fct_orders`) and table dimensions (`dim_users`, `dim_date`, `dim_campaigns`).
  - `snapshots/` — SCD Type 2 snapshot `snap_crm_campaigns` (`timestamp` strategy on `updated_at`, `invalidate_hard_deletes=true`).
  - `tests/` — custom singular data quality tests (revenue reconciliation, duplicate session check, session timestamp validity).

## Key Commands

Run from `ga4-bigquery-dbt-lakehouse/` (see `Makefile` for shorthand; on Windows without `make`, run commands directly in PowerShell):

```bash
make setup    # pip install -r requirements.txt && dbt deps
make lint     # sqlfluff lint models/ macros/ tests/ snapshots/ && dbt parse
make build    # dbt build (runs seed -> staging -> snapshot -> intermediate -> marts -> tests)
make test     # dbt test
make docs     # dbt docs generate && dbt docs serve --port 8080
```

For cheaper BigQuery iteration, override the shard window:

```bash
dbt build --vars '{"start_date": "20210125", "end_date": "20210131"}'
```

## Non-Negotiable Architecture & GA4 Rules

1. **Preserve model grains & prevent fan-out:**
   - Never unnest `items[]` inside `stg_ga4__events`; keep item rows in `stg_ga4__event_items` and pre-aggregate to `event_sk` before joining to `fct_orders`.
   - Always pair `ga_session_id` with `user_pseudo_id` for `session_key` (`ga_session_id` is only unique per user).
   - Keep `event_sk` hashing identical between `stg_ga4__events` and `stg_ga4__event_items`.
   - Events with `NULL` `ga_session_id` stay in `fct_events` and are excluded from `int_ga4__sessions` / `fct_sessions`.
   - Preserve `dim_users`'s `FULL OUTER JOIN` over `fct_sessions` and `fct_orders` so both foreign-key tests hold.
2. **Use existing macros instead of ad-hoc `UNNEST` boilerplate:**
   - Use `get_event_param(param_name, value_type)` and `get_event_param_numeric(param_name)` from `macros/get_event_param.sql` (both include `LIMIT 1`).
   - Extract `event_params` once in an `extracted` CTE before deriving keys or downstream expressions.
3. **Stick to the 2020–2021 GA4 sample schema:**
   - Do **not** reference newer GA4 fields absent from `ga4_obfuscated_sample_ecommerce` (such as `collected_traffic_source` or `session_traffic_source_last_click`).
   - Keep `session_engaged` extraction tolerant of both `string_value` (`'1'`) and `int_value` (`1`).
4. **SCD Type 2 & unmapped campaign integrity:**
   - `seeds/crm_campaigns.csv` keys `(lower(trim(source)), lower(trim(medium)), lower(trim(campaign_name)))` must remain unique so the `as-of` range join in `int_ga4__attribution_joined` never fans out.
   - Keep `updated_at` in `crm_campaigns.csv` at or before `2020-10-01 00:00:00` for baseline rows so they cover the `2020-11-01`–`2021-01-31` sample window.
   - Preserve the `'__unmapped__'` (`var('unmapped_campaign_sk')`) fallback row in `dim_campaigns` and `coalesce(..., var('unmapped_campaign_sk'))` in attribution joins.
5. **Incremental BigQuery conventions:**
   - Keep `incremental_strategy='merge'`, daily `partition_by`, relevant `cluster_by`, `on_schema_change='append_new_columns'`, and `var('incremental_lookback_days', 3)` on `fct_events`, `fct_sessions`, and `fct_orders`.
   - Do not add `run_query` calls that break credential-less `dbt parse` unless guarded by `execute` and documented.

## SQL & YAML Conventions (`.sqlfluff`)

- **SQL style:** `dialect = bigquery`, `templater = dbt`, max line length `120`.
- **Casing:** lower-case keywords, identifiers, functions, literals, and types.
- **Aliasing & layout:** explicit `as` aliases for tables and columns, 4-space indentation, trailing commas, explicit column lists (avoid `SELECT *` in final selects).
- **Comments:** explain *why* for non-obvious BigQuery/GA4 logic only; keep SQL concise and readable.
- **Docs & tests:** update the corresponding `_*.yml` file whenever adding/renaming a model, column, seed, or snapshot. Maintain `unique`, `not_null`, `accepted_values`, and `relationships` coverage.
- **No fake metrics or proprietary names:** label synthetic seed values clearly as illustrative.

## Security & CI Gotchas

- Never commit `profiles.yml`, service account JSON files, or real GCP project IDs/credentials. Only edit `profiles.yml.example`.
- Keep `location: US` and `maximum_bytes_billed` guardrails in `profiles.yml.example`.
- In `.github/workflows/ci.yml`, `dbt compile` against `dbt-bigquery` may require GCP credentials when resolving live relations for `is_incremental()` models. The commented Workload Identity Federation block is the intended path for authenticated BigQuery CI.
- Note in PR/final summaries when `dbt` or `sqlfluff` could not be executed locally (e.g., missing tools or GCP credentials) rather than claiming unrun checks passed.
