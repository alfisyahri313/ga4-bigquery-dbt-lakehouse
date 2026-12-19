-- Reconciles total purchase revenue in fct_orders against deduplicated purchase events
-- in int_ga4__events_deduped. Fails if floating-point drift or join fan-out exceeds $0.01.
with staging_revenue as (
    select coalesce(sum(purchase_revenue_usd), 0.0) as total_revenue_usd
    from {{ ref('int_ga4__events_deduped') }}
    where event_name = 'purchase'
),

mart_revenue as (
    select coalesce(sum(purchase_revenue_usd), 0.0) as total_revenue_usd
    from {{ ref('fct_orders') }}
)

select
    s.total_revenue_usd as deduped_events_revenue_usd,
    m.total_revenue_usd as fct_orders_revenue_usd,
    abs(s.total_revenue_usd - m.total_revenue_usd) as revenue_delta_usd
from staging_revenue as s
cross join mart_revenue as m
where abs(s.total_revenue_usd - m.total_revenue_usd) > 0.01
