{{
    config(
        materialized='table'
    )
}}

with date_spine as (
    select date_day
    from unnest(
        generate_date_array(
            date('{{ var("date_spine_start") }}'),
            date('{{ var("date_spine_end") }}'),
            interval 1 day
        )
    ) as date_day
)

select
    date_day,
    cast(format_date('%Y%m%d', date_day) as int64) as date_key_int,
    extract(year from date_day) as year_num,
    extract(quarter from date_day) as quarter_num,
    extract(month from date_day) as month_num,
    format_date('%B', date_day) as month_name,
    extract(isoweek from date_day) as iso_week_num,
    extract(day from date_day) as day_of_month,
    extract(dayofweek from date_day) as day_of_week_num,
    format_date('%A', date_day) as day_name,
    extract(dayofweek from date_day) in (1, 7) as is_weekend,
    date_trunc(date_day, month) as month_start_date,
    date_trunc(date_day, quarter) as quarter_start_date,
    format_date('%Y-%m', date_day) as year_month
from date_spine
