{% macro generate_schema_name(custom_schema_name, node) -%}
    {#
        Routes prod models directly to clean dataset names (e.g., staging, marts)
        while isolating non-prod targets under <target.schema>_<custom_schema_name>.
    #}
    {%- set default_schema = target.schema -%}
    {%- if custom_schema_name is none -%}
        {{ default_schema }}
    {%- elif target.name == 'prod' -%}
        {{ custom_schema_name | trim }}
    {%- else -%}
        {{ default_schema }}_{{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
