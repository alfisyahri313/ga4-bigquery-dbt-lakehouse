{{
    config(
        materialized='table'
    )
}}

with campaign_versions as (
    select
        dbt_scd_id as campaign_sk,
        campaign_id,
        source,
        medium,
        campaign_name,
        channel_group,
        campaign_tier,
        owner_team,
        monthly_budget_usd,
        is_active,
        dbt_valid_from,
        dbt_valid_to,
        dbt_valid_to is null as is_current_version
    from {{ ref('snap_crm_campaigns') }}
),

-- Deterministic fallback row preserves referential integrity for unmapped traffic
unmapped_member as (
    select
        '{{ var("unmapped_campaign_sk") }}' as campaign_sk,
        'unmapped' as campaign_id,
        '(unmapped)' as source,
        '(unmapped)' as medium,
        '(unmapped)' as campaign_name,
        'Unmapped / Other' as channel_group,
        'unassigned' as campaign_tier,
        'unassigned' as owner_team,
        0.0 as monthly_budget_usd,
        false as is_active,
        timestamp('1970-01-01 00:00:00 UTC') as dbt_valid_from,
        cast(null as timestamp) as dbt_valid_to,
        true as is_current_version
)

select
    campaign_sk,
    campaign_id,
    source,
    medium,
    campaign_name,
    channel_group,
    campaign_tier,
    owner_team,
    monthly_budget_usd,
    is_active,
    dbt_valid_from,
    dbt_valid_to,
    is_current_version
from campaign_versions

union all

select
    campaign_sk,
    campaign_id,
    source,
    medium,
    campaign_name,
    channel_group,
    campaign_tier,
    owner_team,
    monthly_budget_usd,
    is_active,
    dbt_valid_from,
    dbt_valid_to,
    is_current_version
from unmapped_member
