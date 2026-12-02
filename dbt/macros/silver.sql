-- Same as ts() and coding_for() in legacy/02_silver_transform.py.
-- FHIR timestamps with offsets become UTC timestamps (the profile sets TimeZone UTC).
{% macro ts(expr) -%}
TRY_CAST(({{ expr }}) AS TIMESTAMPTZ)::TIMESTAMP
{%- endmacro %}

-- The first coding whose system matches, not the first coding by position.
{% macro coding_for(json_expr, system, field) -%}
list_filter(from_json({{ json_expr }}, '[{"system":"VARCHAR","code":"VARCHAR","display":"VARCHAR"}]'), lambda c: c.system = '{{ system }}')[1].{{ field }}
{%- endmacro %}
