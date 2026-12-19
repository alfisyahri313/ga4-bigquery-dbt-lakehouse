{{
    config(
        materialized='incremental',
        unique_key='session_key',
        incremental_strategy='merge',
        on_schema_change='append_new_columns',
        partition_by=(
            {
                'field': 'session_date',
                'data_type': 'date',
                'granularity': 'day'
            }
            if var('use_date_partitioning', true)
            else none
        ),
        cluster_by=['channel_group', 'device_category', 'user_pseudo_id']
    )
}}

select
    session_key,
    user_pseudo_id,
    user_id,
    ga_session_id,
    ga_session_number,
    session_date,
    session_start_ts,
    session_end_ts,
    session_duration_seconds,
    total_engagement_time_msec,
    is_engaged_session,
    event_count,
    page_view_count,
    landing_page,
    exit_page,
    traffic_source,
    traffic_medium,
    traffic_campaign,
    campaign_sk,
    campaign_id,
    channel_group,
    campaign_tier,
    is_campaign_mapped,
    device_category,
    device_os,
    device_browser,
    geo_continent,
    geo_country,
    geo_region,
    geo_city,
    platform,
    has_view_item,
    has_add_to_cart,
    has_begin_checkout,
    has_add_payment_info,
    has_purchase,
    view_item_count,
    add_to_cart_count,
    begin_checkout_count,
    purchase_count,
    first_view_item_ts,
    first_add_to_cart_ts,
    first_begin_checkout_ts,
    first_add_payment_info_ts,
    first_purchase_ts,
    session_revenue_usd,
    funnel_stage_reached
from {{ ref('int_ga4__attribution_joined') }}
{% if is_incremental() %}
where
    session_date >= (
        select
            date_sub(
                coalesce(max(existing.session_date), date('1970-01-01')),
                interval {{ var('incremental_lookback_days', 3) }} day
            )
        from {{ this }} as existing
    )
{% endif %}
