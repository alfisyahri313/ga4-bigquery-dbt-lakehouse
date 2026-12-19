{{
    config(
        materialized='incremental',
        unique_key='transaction_key',
        incremental_strategy='merge',
        on_schema_change='append_new_columns',
        partition_by=(
            {
                'field': 'order_date',
                'data_type': 'date',
                'granularity': 'day'
            }
            if var('use_date_partitioning', true)
            else none
        ),
        cluster_by=['channel_group', 'user_pseudo_id']
    )
}}

with purchase_events as (
    select
        coalesce(transaction_id, event_sk) as transaction_key,
        transaction_id,
        event_sk,
        session_key,
        user_pseudo_id,
        user_id,
        event_date as order_date,
        event_ts as order_ts,
        currency,
        total_item_quantity,
        unique_items,
        coalesce(purchase_revenue_usd, 0.0) as purchase_revenue_usd,
        coalesce(shipping_value_usd, 0.0) as shipping_value_usd,
        coalesce(tax_value_usd, 0.0) as tax_value_usd,
        coalesce(refund_value_usd, 0.0) as refund_value_usd,
        device_category,
        geo_country,
        platform
    from {{ ref('int_ga4__events_deduped') }}
    where
        event_name = 'purchase'
    {% if is_incremental() %}
    and event_date >= (
        select
            date_sub(
                coalesce(max(existing.order_date), date('1970-01-01')),
                interval {{ var('incremental_lookback_days', 3) }} day
            )
        from {{ this }} as existing
    )
    {% endif %}
),

-- Pre-aggregate items to event grain so joining never fans out order revenue
item_rollups as (
    select
        event_sk,
        count(*) as line_item_count,
        sum(item_quantity) as item_quantity_sum,
        sum(coalesce(item_revenue_usd, 0.0)) as item_revenue_sum_usd
    from {{ ref('stg_ga4__event_items') }}
    where
        event_name = 'purchase'
    {% if is_incremental() %}
    and event_date >= (
        select
            date_sub(
                coalesce(max(existing.order_date), date('1970-01-01')),
                interval {{ var('incremental_lookback_days', 3) }} day
            )
        from {{ this }} as existing
    )
    {% endif %}
    group by event_sk
),

session_attribution as (
    select
        session_key,
        campaign_sk,
        campaign_id,
        channel_group,
        campaign_tier,
        traffic_source,
        traffic_medium,
        traffic_campaign
    from {{ ref('int_ga4__attribution_joined') }}
)

select
    p.transaction_key,
    p.transaction_id,
    p.event_sk,
    p.session_key,
    p.user_pseudo_id,
    p.user_id,
    p.order_date,
    p.order_ts,
    p.currency,
    p.total_item_quantity,
    p.unique_items,
    coalesce(i.line_item_count, 0) as line_item_count,
    coalesce(i.item_quantity_sum, 0) as item_quantity_sum,
    coalesce(i.item_revenue_sum_usd, 0.0) as item_revenue_sum_usd,
    p.purchase_revenue_usd,
    p.shipping_value_usd,
    p.tax_value_usd,
    p.refund_value_usd,
    coalesce(a.campaign_sk, '{{ var("unmapped_campaign_sk") }}') as campaign_sk,
    coalesce(a.campaign_id, 'unmapped') as campaign_id,
    coalesce(a.channel_group, 'Unmapped / Other') as channel_group,
    coalesce(a.campaign_tier, 'unassigned') as campaign_tier,
    coalesce(a.traffic_source, '(direct)') as traffic_source,
    coalesce(a.traffic_medium, '(none)') as traffic_medium,
    coalesce(a.traffic_campaign, '(direct)') as traffic_campaign,
    p.device_category,
    p.geo_country,
    p.platform
from purchase_events as p
left join item_rollups as i
    on p.event_sk = i.event_sk
left join session_attribution as a
    on p.session_key = a.session_key
