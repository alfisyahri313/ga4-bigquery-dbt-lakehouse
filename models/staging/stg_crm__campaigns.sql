select
    trim(campaign_id) as campaign_id,
    lower(trim(source)) as source,
    lower(trim(medium)) as medium,
    lower(trim(campaign_name)) as campaign_name,
    trim(channel_group) as channel_group,
    lower(trim(campaign_tier)) as campaign_tier,
    lower(trim(owner_team)) as owner_team,
    cast(monthly_budget_usd as float64) as monthly_budget_usd,
    cast(is_active as bool) as is_active,
    cast(updated_at as timestamp) as updated_at
from {{ ref('crm_campaigns') }}
