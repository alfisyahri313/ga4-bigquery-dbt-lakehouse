{% macro get_event_param(param_name, value_type='string_value') -%}
    {#
        Extracts a scalar value from GA4's nested event_params ARRAY<STRUCT>.
        LIMIT 1 guards against rare duplicate keys in raw exports without fanning out rows.
    #}
    (
        select ep.value.{{ value_type }}
        from unnest(event_params) as ep
        where ep.key = '{{ param_name }}'
        limit 1
    )
{%- endmacro %}


{% macro get_event_param_numeric(param_name) -%}
    {#
        GA4 exports numeric parameters into whichever typed slot matches the client payload
        (int_value, float_value, or double_value). Coalescing avoids silent NULLs.
    #}
    (
        select
            coalesce(
                cast(ep.value.int_value as float64),
                cast(ep.value.float_value as float64),
                ep.value.double_value
            )
        from unnest(event_params) as ep
        where ep.key = '{{ param_name }}'
        limit 1
    )
{%- endmacro %}
