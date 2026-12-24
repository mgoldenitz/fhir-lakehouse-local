-- Same as coding_for() in legacy/02_silver_transform.py. ts() is in dialect.sql.
-- The first coding whose system matches, not the first coding by position.
{% macro coding_for(json_expr, system, field) %}{{ return(adapter.dispatch('coding_for')(json_expr, system, field)) }}{% endmacro %}
{% macro default__coding_for(json_expr, system, field) -%}
list_filter(from_json({{ json_expr }}, '[{"system":"VARCHAR","code":"VARCHAR","display":"VARCHAR"}]'), lambda x: x.system = '{{ system }}')[1].{{ field }}
{%- endmacro %}
{% macro spark__coding_for(json_expr, system, field) -%}
get(filter(from_json({{ json_expr }}, 'array<struct<system:string,code:string,display:string>>'), x -> x.system = '{{ system }}'), 0).{{ field }}
{%- endmacro %}

-- Text of a US Core patient extension (race or ethnicity): the last nested extension holds it.
{% macro us_core_text(json_expr, name) %}{{ return(adapter.dispatch('us_core_text')(json_expr, name)) }}{% endmacro %}
{% macro default__us_core_text(json_expr, name) -%}
(SELECT list_filter(from_json({{ json_expr }}, '[{"url":"VARCHAR","extension":[{"url":"VARCHAR","valueString":"VARCHAR"}]}]'),
                           lambda e: e.url LIKE '%{{ name }}')[1].extension[-1].valueString)
{%- endmacro %}
{% macro spark__us_core_text(json_expr, name) -%}
try_element_at(get(filter(from_json({{ json_expr }}, 'array<struct<url:string,extension:array<struct<url:string,valueString:string>>>>'),
                          e -> e.url LIKE '%{{ name }}'), 0).extension, -1).valueString
{%- endmacro %}
