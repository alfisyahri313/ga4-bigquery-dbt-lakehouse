{% snapshot snap_crm_campaigns %}

{{
    config(
        unique_key='campaign_id',
        strategy='timestamp',
        updated_at='updated_at',
        invalidate_hard_deletes=true
    )
}}

select
    campaign_id,
    source,
    medium,
    campaign_name,
    channel_group,
    campaign_tier,
    owner_team,
    monthly_budget_usd,
    is_active,
    updated_at
from {{ ref('stg_crm__campaigns') }}

{% endsnapshot %}
