-- Validates session timeline integrity and non-negative duration/engagement metrics.
select
    session_key,
    session_start_ts,
    session_end_ts,
    session_duration_seconds,
    total_engagement_time_msec
from {{ ref('fct_sessions') }}
where
    session_end_ts < session_start_ts
    or session_duration_seconds < 0
    or total_engagement_time_msec < 0
