-- Same as the pkey and ref_id macros in legacy/02_silver_transform.py, so Bronze keys match Silver keys.
-- shortcut: the salt is rendered into compiled SQL under dbt/target (gitignored); neither database has a getenv() to avoid that.
{% macro pkey(kind, id_expr) -%}
{%- set salt = env_var("FHIR_HASH_SALT", "local-dev-salt-change-me") | replace("'", "''") -%}
{{ sha256_hex("'" ~ salt ~ "' || '|' || '" ~ kind ~ "' || '|' || " ~ id_expr) }}
{%- endmacro %}

{% macro ref_id(ref_expr) -%}
regexp_extract({{ ref_expr }}, '([^/:]+)$', 1)
{%- endmacro %}
