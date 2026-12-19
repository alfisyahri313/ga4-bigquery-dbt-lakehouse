-- Deduplicates raw GA4 event hits using the composite fingerprint from stg_ga4__events.
-- Retains the row with the latest server timestamp offset when duplicate SDK hits occur.
select
    event_sk,
    session_key,
    event_date,
    event_ts,
    event_timestamp_micros,
    event_name,
    event_bundle_sequence_id,
    event_server_timestamp_offset,
    event_value_in_usd,
    user_pseudo_id,
    user_id,
    user_first_touch_ts,
    ga_session_id,
    ga_session_number,
    page_location,
    page_title,
    page_referrer,
    engagement_time_msec,
    is_session_engaged,
    currency,
    traffic_source,
    traffic_medium,
    traffic_campaign,
    device_category,
    device_os,
    device_browser,
    device_language,
    geo_continent,
    geo_country,
    geo_region,
    geo_city,
    platform,
    stream_id,
    transaction_id,
    total_item_quantity,
    purchase_revenue_usd,
    purchase_revenue,
    refund_value_usd,
    shipping_value_usd,
    tax_value_usd,
    unique_items
from {{ ref('stg_ga4__events') }}
qualify row_number() over (
    partition by event_sk
    order by
        event_server_timestamp_offset desc nulls last,
        event_ts desc
) = 1
