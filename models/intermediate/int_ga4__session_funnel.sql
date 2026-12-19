with session_events as (
    select
        session_key,
        event_name,
        event_ts,
        purchase_revenue_usd
    from {{ ref('int_ga4__events_deduped') }}
    where session_key is not null
),

funnel_metrics as (
    select
        session_key,
        logical_or(event_name = 'view_item') as has_view_item,
        logical_or(event_name = 'add_to_cart') as has_add_to_cart,
        logical_or(event_name = 'begin_checkout') as has_begin_checkout,
        logical_or(event_name = 'add_payment_info') as has_add_payment_info,
        logical_or(event_name = 'purchase') as has_purchase,
        countif(event_name = 'view_item') as view_item_count,
        countif(event_name = 'add_to_cart') as add_to_cart_count,
        countif(event_name = 'begin_checkout') as begin_checkout_count,
        countif(event_name = 'purchase') as purchase_count,
        min(case when event_name = 'view_item' then event_ts end) as first_view_item_ts,
        min(case when event_name = 'add_to_cart' then event_ts end) as first_add_to_cart_ts,
        min(case when event_name = 'begin_checkout' then event_ts end) as first_begin_checkout_ts,
        min(case when event_name = 'add_payment_info' then event_ts end) as first_add_payment_info_ts,
        min(case when event_name = 'purchase' then event_ts end) as first_purchase_ts,
        coalesce(
            sum(case when event_name = 'purchase' then purchase_revenue_usd end),
            0.0
        ) as session_revenue_usd
    from session_events
    group by session_key
)

select
    session_key,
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
    case
        when has_purchase then 'purchase'
        when has_add_payment_info then 'add_payment_info'
        when has_begin_checkout then 'begin_checkout'
        when has_add_to_cart then 'add_to_cart'
        when has_view_item then 'view_item'
        else 'browsing'
    end as funnel_stage_reached
from funnel_metrics
