-- Defense-in-depth check ensuring incremental merges and SCD2 campaign joins
-- never introduce duplicate session_key records in fct_sessions.
select
    session_key,
    count(*) as row_count
from {{ ref('fct_sessions') }}
group by session_key
having count(*) > 1
