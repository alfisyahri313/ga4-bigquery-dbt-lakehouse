with source_events as (
    select
        event_date,
        event_timestamp,
        event_name,
        event_params,
        event_bundle_sequence_id,
        event_server_timestamp_offset,
        event_value_in_usd,
        user_id,
        user_pseudo_id,
        user_first_touch_timestamp,
        platform,
        stream_id,
        device,
        geo,
        traffic_source,
        ecommerce
    from {{ source('ga4', 'events') }}
    where _table_suffix between '{{ var("start_date") }}' and '{{ var("end_date") }}'
),

-- Extract nested event_params once here so downstream expressions reuse scalars
-- without repeating UNNEST subqueries against the raw array.
extracted as (
    select
        parse_date('%Y%m%d', event_date) as event_date,
        timestamp_micros(event_timestamp) as event_ts,
        event_timestamp as event_timestamp_micros,
        event_name,
        event_bundle_sequence_id,
        event_server_timestamp_offset,
        cast(event_value_in_usd as float64) as event_value_in_usd,
        user_pseudo_id,
        nullif(trim(user_id), '') as user_id,
        timestamp_micros(user_first_touch_timestamp) as user_first_touch_ts,
        platform,
        stream_id,

        {{ get_event_param('ga_session_id', 'int_value') }} as ga_session_id,
        {{ get_event_param('ga_session_number', 'int_value') }} as ga_session_number,
        {{ get_event_param('page_location', 'string_value') }} as page_location,
        {{ get_event_param('page_title', 'string_value') }} as page_title,
        {{ get_event_param('page_referrer', 'string_value') }} as page_referrer,
        coalesce(
            cast({{ get_event_param_numeric('engagement_time_msec') }} as int64),
            0
        ) as engagement_time_msec,
        -- GA4 exports session_engaged inconsistently as string ('1') or int (1)
        coalesce(
            {{ get_event_param('session_engaged', 'string_value') }},
            cast({{ get_event_param('session_engaged', 'int_value') }} as string)
        ) = '1' as is_session_engaged,
        {{ get_event_param('currency', 'string_value') }} as currency,
        {{ get_event_param('source', 'string_value') }} as param_source,
        {{ get_event_param('medium', 'string_value') }} as param_medium,
        {{ get_event_param('campaign', 'string_value') }} as param_campaign,

        traffic_source.source as raw_traffic_source,
        traffic_source.medium as raw_traffic_medium,
        traffic_source.name as raw_traffic_name,

        device.category as device_category,
        device.operating_system as device_os,
        device.web_info.browser as device_browser,
        device.language as device_language,

        geo.continent as geo_continent,
        geo.country as geo_country,
        geo.region as geo_region,
        geo.city as geo_city,

        nullif(nullif(trim(ecommerce.transaction_id), ''), '(not set)') as transaction_id,
        cast(ecommerce.total_item_quantity as int64) as total_item_quantity,
        cast(ecommerce.purchase_revenue_in_usd as float64) as purchase_revenue_usd,
        cast(ecommerce.purchase_revenue as float64) as purchase_revenue,
        cast(ecommerce.refund_value_in_usd as float64) as refund_value_usd,
        cast(ecommerce.shipping_value_in_usd as float64) as shipping_value_usd,
        cast(ecommerce.tax_value_in_usd as float64) as tax_value_usd,
        cast(ecommerce.unique_items as int64) as unique_items
    from source_events
)

select
    -- Pre-dedup deterministic fingerprint; guaranteed unique after int_ga4__events_deduped
    {{ dbt_utils.generate_surrogate_key([
        'user_pseudo_id',
        'event_timestamp_micros',
        'event_name',
        'ga_session_id',
        'event_bundle_sequence_id',
        'page_location',
        'transaction_id'
    ]) }} as event_sk,
    -- ga_session_id is only unique per user, so always pair it with user_pseudo_id
    case
        when ga_session_id is not null
            then {{ dbt_utils.generate_surrogate_key(['user_pseudo_id', 'ga_session_id']) }}
    end as session_key,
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
    lower(trim(coalesce(param_source, raw_traffic_source, '(direct)'))) as traffic_source,
    lower(trim(coalesce(param_medium, raw_traffic_medium, '(none)'))) as traffic_medium,
    lower(trim(coalesce(param_campaign, raw_traffic_name, '(direct)'))) as traffic_campaign,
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
from extracted
