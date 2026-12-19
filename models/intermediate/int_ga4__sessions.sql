-- Aggregates deduplicated GA4 events into one row per user session.
-- Events without a ga_session_id remain in fct_events but are excluded here so unrelated
-- hits never collapse into a synthetic shared session.
with session_events as (
    select
        session_key,
        user_pseudo_id,
        user_id,
        ga_session_id,
        ga_session_number,
        event_ts,
        event_bundle_sequence_id,
        event_name,
        page_location,
        engagement_time_msec,
        is_session_engaged,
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
    from {{ ref('int_ga4__events_deduped') }}
    where session_key is not null
)

select
    session_key,
    any_value(user_pseudo_id) as user_pseudo_id,
    array_agg(
        user_id ignore nulls
        order by event_ts desc, event_bundle_sequence_id desc
        limit 1
    )[safe_offset(0)] as user_id,
    any_value(ga_session_id) as ga_session_id,
    max(ga_session_number) as ga_session_number,
    date(min(event_ts)) as session_date,
    min(event_ts) as session_start_ts,
    max(event_ts) as session_end_ts,
    greatest(timestamp_diff(max(event_ts), min(event_ts), second), 0) as session_duration_seconds,
    sum(engagement_time_msec) as total_engagement_time_msec,
    logical_or(is_session_engaged) as is_engaged_session,
    count(*) as event_count,
    countif(event_name = 'page_view') as page_view_count,
    array_agg(
        page_location ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as landing_page,
    array_agg(
        page_location ignore nulls
        order by event_ts desc, event_bundle_sequence_id desc
        limit 1
    )[safe_offset(0)] as exit_page,
    array_agg(
        traffic_source ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as traffic_source,
    array_agg(
        traffic_medium ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as traffic_medium,
    array_agg(
        traffic_campaign ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as traffic_campaign,
    array_agg(
        device_category ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as device_category,
    array_agg(
        device_os ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as device_os,
    array_agg(
        device_browser ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as device_browser,
    array_agg(
        geo_continent ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as geo_continent,
    array_agg(
        geo_country ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as geo_country,
    array_agg(
        geo_region ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as geo_region,
    array_agg(
        geo_city ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as geo_city,
    array_agg(
        platform ignore nulls
        order by event_ts asc, event_bundle_sequence_id asc
        limit 1
    )[safe_offset(0)] as platform
from session_events
group by session_key
