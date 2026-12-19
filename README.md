# ga4-bigquery-dbt-lakehouse

A production-style **dbt Core + BigQuery** analytics engineering repository built on the public [`bigquery-public-data.ga4_obfuscated_sample_ecommerce`](https://developers.google.com/analytics/bigquery/web-ecommerce-demo-dataset) dataset enriched with a synthetic CRM/campaign metadata seed.

It demonstrates how to turn raw, deeply nested GA4 event exports into a tested, cost-conscious, SCD Type 2–aware star schema ready for BI and product analytics.

---

## Problem Statement

Raw GA4 BigQuery exports are designed for ingestion fidelity, not direct BI querying:

- **Nested arrays & inconsistent typing:** Parameters such as `ga_session_id`, `page_location`, and `session_engaged` live inside `event_params` `ARRAY<STRUCT>` fields, and numeric values can land in `int_value`, `float_value`, or `double_value`.
- **Fan-out risk:** Unnesting `items[]` alongside event-level revenue duplicates order metrics if not separated cleanly.
- **No native unique event ID & non-global session IDs:** `ga_session_id` is unique only per `user_pseudo_id`, and SDK retries can emit duplicate hits.
- **Slowly changing attribution metadata:** Marketing channel groupings, tiers, and budgets change over time; overwriting them in place rewrites historical attribution.
- **Query cost exposure:** Unpruned queries against sharded `events_*` tables scan unnecessary partitions on every run.

This project solves those issues with layered dbt modeling, deterministic keys, incremental `merge` partitions, an SCD Type 2 campaign snapshot, and automated data quality tests.

---

## Architecture

```mermaid
flowchart LR
    subgraph Sources["Sources & Seeds"]
        GA4["GA4 Raw Exports\n(events_*)"]
        CSV["Synthetic CRM Seed\n(crm_campaigns.csv)"]
    end

    subgraph Staging["Staging (Views)"]
        STG_EV["stg_ga4__events\n(event_params flattened)"]
        STG_IT["stg_ga4__event_items\n(items[] unnested)"]
        STG_CRM["stg_crm__campaigns"]
    end

    subgraph Snapshots["Snapshots (SCD2)"]
        SNAP["snap_crm_campaigns\n(timestamp strategy)"]
    end

    subgraph Intermediate["Intermediate (Views)"]
        INT_DEDUP["int_ga4__events_deduped"]
        INT_SESS["int_ga4__sessions"]
        INT_FUNNEL["int_ga4__session_funnel"]
        INT_ATTR["int_ga4__attribution_joined\n(as-of SCD2 join)"]
    end

    subgraph Marts["Marts (Star Schema)"]
        FCT_EV["fct_events\n(incremental merge)"]
        FCT_SESS["fct_sessions\n(incremental merge)"]
        FCT_ORD["fct_orders\n(incremental merge)"]
        DIM_USER["dim_users"]
        DIM_DATE["dim_date"]
        DIM_CAMP["dim_campaigns\n(SCD2 + __unmapped__)"]
    end

    GA4 --> STG_EV
    GA4 --> STG_IT
    CSV --> STG_CRM
    STG_CRM --> SNAP

    STG_EV --> INT_DEDUP
    INT_DEDUP --> INT_SESS
    INT_DEDUP --> INT_FUNNEL
    INT_SESS --> INT_ATTR
    INT_FUNNEL --> INT_ATTR
    SNAP --> INT_ATTR

    INT_DEDUP --> FCT_EV
    INT_ATTR --> FCT_SESS
    INT_DEDUP --> FCT_ORD
    STG_IT --> FCT_ORD
    INT_ATTR --> FCT_ORD

    FCT_SESS --> DIM_USER
    FCT_ORD --> DIM_USER
    SNAP --> DIM_CAMP
    DIM_DATE -.-> FCT_EV
    DIM_DATE -.-> FCT_SESS
    DIM_DATE -.-> FCT_ORD
```

---

## Data Lineage & Grain Summary

| Layer | Model | Grain (1 row per…) | Materialization | Key Engineering Choice |
| --- | --- | --- | --- | --- |
| Staging | `stg_ga4__events` | Raw GA4 event hit | View | Shard-pruned via `_TABLE_SUFFIX`; extracts `event_params` once using macros |
| Staging | `stg_ga4__event_items` | Item inside a GA4 event | View | Unnested separately from events to prevent row fan-out |
| Staging | `stg_crm__campaigns` | Synthetic campaign record | View | Normalizes join keys (`lower(trim(...))`) and enforces strict typing |
| Snapshot | `snap_crm_campaigns` | Campaign version (SCD2) | Snapshot | `timestamp` strategy on `updated_at` with `invalidate_hard_deletes=true` |
| Intermediate | `int_ga4__events_deduped` | Deduplicated event | View | `ROW_NUMBER()` on composite hit fingerprint keeping latest server offset |
| Intermediate | `int_ga4__sessions` | User session | View | `session_key` pairs `user_pseudo_id` + `ga_session_id`; excludes null sessions |
| Intermediate | `int_ga4__session_funnel` | User session | View | Ecommerce funnel flags, step counts, and first-occurrence timestamps |
| Intermediate | `int_ga4__attribution_joined` | User session | View | Point-in-time (`as-of`) range join against `snap_crm_campaigns` |
| Marts | `fct_events` | Deduplicated event | Incremental (`merge`) | Partitioned by `event_date`, clustered by `event_name, session_key, user_pseudo_id` |
| Marts | `fct_sessions` | User session | Incremental (`merge`) | Partitioned by `session_date`, clustered by `channel_group, device_category, user_pseudo_id` |
| Marts | `fct_orders` | Purchase order | Incremental (`merge`) | Pre-aggregates items to event grain before joining; preserves exact order revenue |
| Marts | `dim_users` | User (`user_pseudo_id`) | Table | `FULL OUTER JOIN` of session & order rollups guarantees FK integrity |
| Marts | `dim_date` | Calendar day | Table | Generated natively with BigQuery `GENERATE_DATE_ARRAY` |
| Marts | `dim_campaigns` | Campaign version (SCD2) | Table | Adds synthetic `'__unmapped__'` row so fact foreign-key tests always hold |

### Custom Data Quality Tests (`tests/`)

- `assert_fct_orders_revenue_matches_staging.sql` — Reconciles total `purchase_revenue_usd` in `fct_orders` against deduplicated `purchase` events in `int_ga4__events_deduped` (tolerance: `$0.01`).
- `assert_no_duplicate_sessions.sql` — Defense-in-depth check catching accidental fan-out in `fct_sessions` from incremental merges or SCD2 range joins.
- `assert_session_timestamps_valid.sql` — Ensures `session_end_ts >= session_start_ts` and non-negative duration/engagement metrics.

Schema tests across `models/**/_*.yml`, `seeds/_seeds.yml`, and `snapshots/_snapshots.yml` enforce `unique`, `not_null`, `accepted_values`, `relationships`, and `dbt_utils.unique_combination_of_columns`.

---

## BigQuery Cost-Optimization Notes

1. **Shard pruning at ingestion:** `stg_ga4__events` and `stg_ga4__event_items` filter `_TABLE_SUFFIX BETWEEN var('start_date') AND var('end_date')`, limiting bytes scanned immediately at the source view.
2. **Daily partitioning + targeted clustering:** All three fact tables (`fct_events`, `fct_sessions`, `fct_orders`) use daily `DATE` partitions and cluster keys aligned with common BI filter predicates (`event_name`, `channel_group`, `device_category`, `user_pseudo_id`).
3. **Incremental `merge` with configurable lookback:** Reprocesses the trailing `var('incremental_lookback_days', 3)` days on incremental runs to absorb late-arriving hits and cross-midnight sessions without full-table rebuilds.
4. **No nested-array fan-out:** `items[]` is unnested in its own staging model and pre-aggregated to `event_sk` before joining onto `fct_orders`.
5. **Single-pass parameter extraction:** Scalar extraction from `event_params` runs inside one CTE before downstream derivation, keeping repeated `UNNEST` subqueries out of staging expressions.
6. **Per-query byte guardrails:** `profiles.yml.example` sets `maximum_bytes_billed` (`5 GiB` for `dev`, `20 GiB` for `prod`) to fail fast on accidental full scans.

---

## Running Locally

### Option 1: BigQuery Sandbox (Free Tier, No Credit Card Required)

1. Create a Google Cloud project with [BigQuery Sandbox](https://cloud.google.com/bigquery/docs/sandbox) enabled.
2. Install the Google Cloud CLI and authenticate Application Default Credentials:
   ```bash
   gcloud auth application-default login \
     --scopes=https://www.googleapis.com/auth/bigquery,https://www.googleapis.com/auth/cloud-platform
   ```
3. Copy `profiles.yml.example` to `~/.dbt/profiles.yml` and set `project: YOUR_GCP_PROJECT_ID` (keep `location: US` to match `bigquery-public-data`).
4. Install dependencies, lint, build, and test:
   ```bash
   make setup
   make lint
   make build
   make test
   ```
   To run against a smaller date window for faster iteration on **BigQuery Sandbox** (free tier):
   ```bash
   dbt build --vars "{start_date: '20210125', end_date: '20210131', use_date_partitioning: false}"
   ```
   > **Important BigQuery Sandbox notes:**
   > - BigQuery Sandbox enforces a mandatory 60-day partition expiration (`defaultPartitionExpirationMs = 5184000000`). Because `ga4_obfuscated_sample_ecommerce` contains `2020–2021` dates, daily `DATE`-partitioned writes are **silently dropped to 0 rows** unless `use_date_partitioning: false` is passed on Sandbox (our `assert_fct_orders_revenue_matches_staging` test catches this immediately). On billed BigQuery projects, keep the default `use_date_partitioning: true`.
   > - BigQuery Sandbox also disables DML queries (`MERGE`, `UPDATE`, `DELETE`). First-time `CREATE TABLE` runs succeed, while subsequent `dbt snapshot` or incremental `merge` reruns require a billing account (still covered under the 1 TiB/month free tier). On Sandbox reruns, use `dbt build --full-refresh --exclude snap_crm_campaigns --vars "{start_date: '20210125', end_date: '20210131', use_date_partitioning: false}"`.
   >
   > **Windows note:** If `make` is not installed, run the commands inside `Makefile` directly in PowerShell.

### Testing the SCD Type 2 Snapshot

1. Edit a row in `seeds/crm_campaigns.csv` (for example, change `CMP-003`'s `campaign_tier` or `monthly_budget_usd`) and bump its `updated_at` timestamp (e.g., `2020-12-15 00:00:00`).
2. Re-run:
   ```bash
   dbt build --select crm_campaigns stg_crm__campaigns snap_crm_campaigns dim_campaigns fct_sessions fct_orders --full-refresh
   ```
3. Query `dim_campaigns` where `campaign_id = 'CMP-003'` to inspect both historical and current versions. Sessions prior to `2020-12-15` remain attributed to the original version.

### Option 2: Local DuckDB Fallback Notes

Running this repository natively on DuckDB is not configured out of the box because BigQuery's public dataset resides in BigQuery (`US` multi-region) and the SQL uses BigQuery-specific syntax:

- `UNNEST(event_params)` scalar subqueries vs. DuckDB list comprehensions / `list_filter`
- `PARSE_DATE`, `TIMESTAMP_MICROS`, `GENERATE_DATE_ARRAY`, `COUNTIF`, `LOGICAL_OR`, `SAFE_OFFSET`
- `_TABLE_SUFFIX` shard pruning, `partition_by`, and `cluster_by`

If you want to run offline on DuckDB, export a small slice of `events_*` to Parquet, install `dbt-duckdb`, create adapter-specific macro overrides, and swap the `source()` definition to read local Parquet files.

---

## CI/CD & Quality Checks

- **SQLFluff (`.sqlfluff`)**: Configured for `dialect = bigquery` and `templater = dbt` (lower-case keywords/identifiers/types, explicit aliasing, trailing commas).
- **GitHub Actions (`.github/workflows/ci.yml`)**: Runs `dbt deps`, `dbt parse`, `dbt compile`, and `sqlfluff lint` on pull requests and pushes to `main`. A commented **Workload Identity Federation (WIF)** block is included so you can enable authenticated BigQuery CI builds without storing long-lived JSON keys.
- **Makefile**: Simple entrypoints (`setup`, `lint`, `build`, `test`, `docs`, `clean`).

---

## Design Tradeoffs & What I'd Change at Enterprise Scale

| Current Design Choice | Tradeoff | What I'd Change at Enterprise Scale |
| --- | --- | --- |
| Dynamic subquery in incremental filter (`>= (select date_sub(max(...)) from {{ this }})`) | Keeps SQL clean and safe for credential-less parsing, but BigQuery does not always prune target-table partitions as aggressively as with a static literal | Pre-compute the cutoff date into a variable via `run_query` (guarded by `execute`) or orchestrate `--vars` date windows from Airflow / Dagster |
| Views for `staging` and `intermediate` | Zero extra storage cost and fast iteration on the 92-day sample | Materialize `int_ga4__events_deduped` and `int_ga4__sessions` as incremental partitioned tables (or cluster-aligned materialized tables) once daily event volume exceeds tens of millions of rows |
| `traffic_source` struct + `event_params` fallback | Accurate for the 2020–2021 GA4 sample schema | Use `collected_traffic_source` and `session_traffic_source_last_click` (available in newer GA4 exports) and build explicit multi-touch attribution models |
| Seed CSV (`crm_campaigns.csv`) for CRM metadata | Easy to clone and inspect for portfolio/demo purposes | Replace with an ELT connector (Fivetran/Airbyte) loading raw CRM tables into Bronze/Raw datasets with dbt source freshness SLAs |
| Composite hash deduplication in SQL | Catches SDK retries without relying on absent GA4 event IDs | Pair with upstream ingestion timestamps, dead-letter monitoring, and partition-scoped deduplication |
| No `events_intraday_*` handling | `ga4_obfuscated_sample_ecommerce` has only final daily tables | Union `events_intraday_*` with final `events_*` (excluding overlapping dates) when near-real-time reporting is required |
| Full `dbt build` in sample CI block | Simple to read and run on a 7-day slice | Enable dbt **Slim CI** (`dbt build --select state:modified+ --defer --state prod_manifest/`) against an ephemeral PR dataset with automatic TTL expiry |
