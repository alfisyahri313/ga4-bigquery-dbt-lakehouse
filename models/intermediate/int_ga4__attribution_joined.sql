with sessions as (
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
        device_category,
        device_os,
        device_browser,
        geo_continent,
        geo_country,
        geo_region,
        geo_city,
        platform
    from {{ ref('int_ga4__sessions') }}
),

funnel as (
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
        funnel_stage_reached
    from {{ ref('int_ga4__session_funnel') }}
),

campaign_history as (
    select
        dbt_scd_id,
        campaign_id,
        source,
        medium,
        campaign_name,
        channel_group,
        campaign_tier,
        dbt_valid_from,
        dbt_valid_to
    from {{ ref('snap_crm_campaigns') }}
)

select
    s.session_key,
    s.user_pseudo_id,
    s.user_id,
    s.ga_session_id,
    s.ga_session_number,
    s.session_date,
    s.session_start_ts,
    s.session_end_ts,
    s.session_duration_seconds,
    s.total_engagement_time_msec,
    s.is_engaged_session,
    s.event_count,
    s.page_view_count,
    s.landing_page,
    s.exit_page,
    s.traffic_source,
    s.traffic_medium,
    s.traffic_campaign,
    s.device_category,
    s.device_os,
    s.device_browser,
    s.geo_continent,
    s.geo_country,
    s.geo_region,
    s.geo_city,
    s.platform,

    coalesce(f.has_view_item, false) as has_view_item,
    coalesce(f.has_add_to_cart, false) as has_add_to_cart,
    coalesce(f.has_begin_checkout, false) as has_begin_checkout,
    coalesce(f.has_add_payment_info, false) as has_add_payment_info,
    coalesce(f.has_purchase, false) as has_purchase,
    coalesce(f.view_item_count, 0) as view_item_count,
    coalesce(f.add_to_cart_count, 0) as add_to_cart_count,
    coalesce(f.begin_checkout_count, 0) as begin_checkout_count,
    coalesce(f.purchase_count, 0) as purchase_count,
    f.first_view_item_ts,
    f.first_add_to_cart_ts,
    f.first_begin_checkout_ts,
    f.first_add_payment_info_ts,
    f.first_purchase_ts,
    coalesce(f.session_revenue_usd, 0.0) as session_revenue_usd,
    coalesce(f.funnel_stage_reached, 'browsing') as funnel_stage_reached,

    -- Point-in-time (as-of) lookup into SCD Type 2 snapshot preserves historical tier/channel
    coalesce(c.dbt_scd_id, '{{ var("unmapped_campaign_sk") }}') as campaign_sk,
    coalesce(c.campaign_id, 'unmapped') as campaign_id,
    coalesce(c.channel_group, 'Unmapped / Other') as channel_group,
    coalesce(c.campaign_tier, 'unassigned') as campaign_tier,
    c.dbt_scd_id is not null as is_campaign_mapped
from sessions as s
left join funnel as f
    on s.session_key = f.session_key
left join campaign_history as c
    on
        s.traffic_source = c.source
        and s.traffic_medium = c.medium
        and s.traffic_campaign = c.campaign_name
        and s.session_start_ts >= c.dbt_valid_from
        and (c.dbt_valid_to is null or s.session_start_ts < c.dbt_valid_to)
