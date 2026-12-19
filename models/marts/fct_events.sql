{{
    config(
        materialized='incremental',
        unique_key='event_sk',
        incremental_strategy='merge',
        on_schema_change='append_new_columns',
        partition_by=(
            {
                'field': 'event_date',
                'data_type': 'date',
                'granularity': 'day'
            }
            if var('use_date_partitioning', true)
            else none
        ),
        cluster_by=['event_name', 'session_key', 'user_pseudo_id']
    )
}}

select
    event_sk,
    session_key,
    event_date,
    event_ts,
    event_name,
    user_pseudo_id,
    user_id,
    ga_session_id,
    ga_session_number,
    page_location,
    page_title,
    page_referrer,
    engagement_time_msec,
    is_session_engaged,
    currency,
    event_value_in_usd,
    traffic_source,
    traffic_medium,
    traffic_campaign,
    device_category,
    device_os,
    device_browser,
    geo_continent,
    geo_country,
    geo_region,
    geo_city,
    platform,
    transaction_id,
    total_item_quantity,
    purchase_revenue_usd,
    refund_value_usd,
    shipping_value_usd,
    tax_value_usd,
    unique_items
from {{ ref('int_ga4__events_deduped') }}
{% if is_incremental() %}
where
    event_date >= (
        select
            date_sub(
                coalesce(max(existing.event_date), date('1970-01-01')),
                interval {{ var('incremental_lookback_days', 3) }} day
            )
        from {{ this }} as existing
    )
{% endif %}
