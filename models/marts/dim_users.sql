{{
    config(
        materialized='table',
        cluster_by=['first_channel_group', 'first_country']
    )
}}

with user_sessions as (
    select
        user_pseudo_id,
        array_agg(
            user_id ignore nulls
            order by session_start_ts desc
            limit 1
        )[safe_offset(0)] as user_id,
        min(session_date) as first_seen_date,
        max(session_date) as last_seen_date,
        min(session_start_ts) as first_session_ts,
        max(session_end_ts) as last_session_ts,
        array_agg(
            channel_group ignore nulls
            order by session_start_ts asc
            limit 1
        )[safe_offset(0)] as first_channel_group,
        array_agg(
            traffic_source ignore nulls
            order by session_start_ts asc
            limit 1
        )[safe_offset(0)] as first_traffic_source,
        array_agg(
            traffic_medium ignore nulls
            order by session_start_ts asc
            limit 1
        )[safe_offset(0)] as first_traffic_medium,
        array_agg(
            traffic_campaign ignore nulls
            order by session_start_ts asc
            limit 1
        )[safe_offset(0)] as first_campaign_name,
        array_agg(
            device_category ignore nulls
            order by session_start_ts asc
            limit 1
        )[safe_offset(0)] as first_device_category,
        array_agg(
            geo_country ignore nulls
            order by session_start_ts asc
            limit 1
        )[safe_offset(0)] as first_country,
        count(*) as lifetime_sessions,
        countif(is_engaged_session) as lifetime_engaged_sessions,
        sum(page_view_count) as lifetime_page_views
    from {{ ref('fct_sessions') }}
    group by user_pseudo_id
),

user_orders as (
    select
        user_pseudo_id,
        count(*) as lifetime_orders,
        sum(purchase_revenue_usd) as lifetime_revenue_usd,
        min(order_date) as first_order_date,
        max(order_date) as last_order_date
    from {{ ref('fct_orders') }}
    group by user_pseudo_id
)

-- FULL OUTER JOIN guarantees referential integrity for both fct_sessions and fct_orders,
-- even if a purchase event arrives without a ga_session_id.
select
    coalesce(s.user_pseudo_id, o.user_pseudo_id) as user_pseudo_id,
    s.user_id,
    coalesce(s.first_seen_date, o.first_order_date) as first_seen_date,
    coalesce(s.last_seen_date, o.last_order_date) as last_seen_date,
    s.first_session_ts,
    s.last_session_ts,
    coalesce(s.first_channel_group, 'Unmapped / Other') as first_channel_group,
    coalesce(s.first_traffic_source, '(direct)') as first_traffic_source,
    coalesce(s.first_traffic_medium, '(none)') as first_traffic_medium,
    coalesce(s.first_campaign_name, '(direct)') as first_campaign_name,
    s.first_device_category,
    s.first_country,
    coalesce(s.lifetime_sessions, 0) as lifetime_sessions,
    coalesce(s.lifetime_engaged_sessions, 0) as lifetime_engaged_sessions,
    coalesce(s.lifetime_page_views, 0) as lifetime_page_views,
    coalesce(o.lifetime_orders, 0) as lifetime_orders,
    coalesce(o.lifetime_revenue_usd, 0.0) as lifetime_revenue_usd,
    coalesce(o.lifetime_orders, 0) > 0 as is_purchaser,
    o.first_order_date,
    o.last_order_date,
    case
        when o.first_order_date is not null and s.first_seen_date is not null
            then greatest(date_diff(o.first_order_date, s.first_seen_date, day), 0)
    end as days_to_first_purchase
from user_sessions as s
full outer join user_orders as o
    on s.user_pseudo_id = o.user_pseudo_id
