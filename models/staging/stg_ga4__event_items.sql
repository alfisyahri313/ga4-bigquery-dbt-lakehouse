with source_events as (
    select
        event_date,
        event_timestamp,
        event_name,
        event_params,
        event_bundle_sequence_id,
        event_server_timestamp_offset,
        user_pseudo_id,
        ecommerce,
        items
    from {{ source('ga4', 'events') }}
    where
        _table_suffix between '{{ var("start_date") }}' and '{{ var("end_date") }}'
        and array_length(items) > 0
),

-- Mirror the exact key fields used in stg_ga4__events so event_sk aligns 1:1
event_keys as (
    select
        parse_date('%Y%m%d', event_date) as event_date,
        timestamp_micros(event_timestamp) as event_ts,
        event_timestamp as event_timestamp_micros,
        event_name,
        event_bundle_sequence_id,
        event_server_timestamp_offset,
        user_pseudo_id,
        {{ get_event_param('ga_session_id', 'int_value') }} as ga_session_id,
        {{ get_event_param('page_location', 'string_value') }} as page_location,
        nullif(nullif(trim(ecommerce.transaction_id), ''), '(not set)') as transaction_id,
        items
    from source_events
),

unnested_items as (
    select
        {{ dbt_utils.generate_surrogate_key([
            'ek.user_pseudo_id',
            'ek.event_timestamp_micros',
            'ek.event_name',
            'ek.ga_session_id',
            'ek.event_bundle_sequence_id',
            'ek.page_location',
            'ek.transaction_id'
        ]) }} as event_sk,
        item_index,
        ek.event_date,
        ek.event_ts,
        ek.event_server_timestamp_offset,
        ek.event_name,
        ek.user_pseudo_id,
        ek.transaction_id,
        nullif(trim(item.item_id), '') as item_id,
        nullif(trim(item.item_name), '') as item_name,
        nullif(trim(item.item_brand), '') as item_brand,
        nullif(trim(item.item_variant), '') as item_variant,
        nullif(trim(item.item_category), '') as item_category,
        nullif(trim(item.item_category2), '') as item_category2,
        cast(item.price_in_usd as float64) as item_price_usd,
        cast(item.price as float64) as item_price,
        coalesce(cast(item.quantity as int64), 0) as item_quantity,
        cast(item.item_revenue_in_usd as float64) as item_revenue_usd,
        cast(item.item_revenue as float64) as item_revenue,
        cast(item.item_refund_in_usd as float64) as item_refund_usd,
        nullif(trim(item.coupon), '') as coupon,
        nullif(trim(item.item_list_name), '') as item_list_name,
        nullif(trim(item.promotion_id), '') as promotion_id,
        nullif(trim(item.promotion_name), '') as promotion_name
    from event_keys as ek
    cross join unnest(ek.items) as item with offset as item_index
)

select
    {{ dbt_utils.generate_surrogate_key(['event_sk', 'item_index']) }} as event_item_sk,
    event_sk,
    item_index,
    event_date,
    event_ts,
    event_name,
    user_pseudo_id,
    transaction_id,
    item_id,
    item_name,
    item_brand,
    item_variant,
    item_category,
    item_category2,
    item_price_usd,
    item_price,
    item_quantity,
    item_revenue_usd,
    item_revenue,
    item_refund_usd,
    coupon,
    item_list_name,
    promotion_id,
    promotion_name
from unnested_items
-- Keep ordering aligned with int_ga4__events_deduped so duplicate events never multiply item rows
qualify row_number() over (
    partition by event_sk, item_index
    order by
        event_server_timestamp_offset desc nulls last,
        event_ts desc
) = 1
