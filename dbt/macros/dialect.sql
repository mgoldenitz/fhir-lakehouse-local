-- SQL that DuckDB and Databricks write differently. default__ is DuckDB, spark__ is Databricks
-- (dbt-databricks falls back to spark__). Both versions of a macro must return the same values.

-- Bronze stores each resource as JSON text. DuckDB parses it once; Databricks reads paths from the text.
{% macro json_column(col) %}{{ return(adapter.dispatch('json_column')(col)) }}{% endmacro %}
{% macro default__json_column(col) %}{{ col }}::JSON{% endmacro %}
{% macro spark__json_column(col) %}{{ col }}{% endmacro %}

-- Value at a JSON path as text.
{% macro json_text(col, path) %}{{ return(adapter.dispatch('json_text')(col, path)) }}{% endmacro %}
{% macro default__json_text(col, path) %}({{ col }}->>'{{ path }}'){% endmacro %}
{% macro spark__json_text(col, path) %}get_json_object({{ col }}, '{{ path }}'){% endmacro %}

-- Object or array at a JSON path, still as JSON.
{% macro json_node(col, path) %}{{ return(adapter.dispatch('json_node')(col, path)) }}{% endmacro %}
{% macro default__json_node(col, path) %}{{ col }}->'{{ path }}'{% endmacro %}
{% macro spark__json_node(col, path) %}get_json_object({{ col }}, '{{ path }}'){% endmacro %}

-- FROM item: one row per element of a JSON array, with the columns idx (from 0) and comp (the element as JSON).
{% macro json_elements(col, path, alias) %}{{ return(adapter.dispatch('json_elements')(col, path, alias)) }}{% endmacro %}
{% macro default__json_elements(col, path, alias) -%}
LATERAL (SELECT unnest(range(json_array_length({{ col }}->'{{ path }}')::BIGINT)) AS idx) {{ alias }}_i,
     LATERAL (SELECT {{ alias }}_i.idx AS idx, {{ col }}->'{{ path }}'->({{ alias }}_i.idx::INTEGER) AS comp) {{ alias }}
{%- endmacro %}
{% macro spark__json_elements(col, path, alias) -%}
LATERAL posexplode(from_json(get_json_object({{ col }}, '{{ path }}'), 'array<string>')) AS {{ alias }}(idx, comp)
{%- endmacro %}

-- FHIR timestamps with offsets become UTC timestamps (the DuckDB profile sets UTC, and run_databricks.py checks it).
{% macro ts(expr) %}{{ return(adapter.dispatch('ts')(expr)) }}{% endmacro %}
{% macro default__ts(expr) %}TRY_CAST(({{ expr }}) AS TIMESTAMPTZ)::TIMESTAMP{% endmacro %}
{% macro spark__ts(expr) %}TRY_CAST(({{ expr }}) AS TIMESTAMP){% endmacro %}

{% macro add_days(ts_expr, days) %}{{ return(adapter.dispatch('add_days')(ts_expr, days)) }}{% endmacro %}
{% macro default__add_days(ts_expr, days) %}{{ ts_expr }} + to_days({{ days }}){% endmacro %}
{% macro spark__add_days(ts_expr, days) %}timestampadd(DAY, {{ days }}, {{ ts_expr }}){% endmacro %}

-- Minute boundaries between two timestamps. Databricks timestampdiff counts full minutes, so it is not the same.
{% macro minutes_between(start_expr, end_expr) %}{{ return(adapter.dispatch('minutes_between')(start_expr, end_expr)) }}{% endmacro %}
{% macro default__minutes_between(start_expr, end_expr) %}date_diff('minute', {{ start_expr }}, {{ end_expr }}){% endmacro %}
{% macro spark__minutes_between(start_expr, end_expr) -%}
CAST(floor(unix_timestamp({{ end_expr }}) / 60) - floor(unix_timestamp({{ start_expr }}) / 60) AS DOUBLE)
{%- endmacro %}

-- Full years between two dates. From Feb 29, a year is full on Feb 28, as in DuckDB.
{% macro full_years(start_date, end_date) %}{{ return(adapter.dispatch('full_years')(start_date, end_date)) }}{% endmacro %}
{% macro default__full_years(start_date, end_date) %}date_sub('year', {{ start_date }}, {{ end_date }}){% endmacro %}
{% macro spark__full_years(start_date, end_date) -%}
CAST(year({{ end_date }}) - year({{ start_date }})
    - CASE WHEN add_months({{ start_date }}, 12 * (year({{ end_date }}) - year({{ start_date }}))) > {{ end_date }} THEN 1 ELSE 0 END AS BIGINT)
{%- endmacro %}

{% macro sha256_hex(expr) %}{{ return(adapter.dispatch('sha256_hex')(expr)) }}{% endmacro %}
{% macro default__sha256_hex(expr) %}sha256({{ expr }}){% endmacro %}
{% macro spark__sha256_hex(expr) %}sha2({{ expr }}, 256){% endmacro %}

{% macro hex_to_bigint(expr) %}{{ return(adapter.dispatch('hex_to_bigint')(expr)) }}{% endmacro %}
{% macro default__hex_to_bigint(expr) %}('0x' || {{ expr }})::BIGINT{% endmacro %}
{% macro spark__hex_to_bigint(expr) %}CAST(conv({{ expr }}, 16, 10) AS BIGINT){% endmacro %}

-- Aggregates that depend on row order. order_cols is a list of column names without NULLs.
{% macro first_by(expr, order_cols) %}{{ return(adapter.dispatch('first_by')(expr, order_cols)) }}{% endmacro %}
{% macro default__first_by(expr, order_cols) %}first({{ expr }} ORDER BY {{ order_cols | join(', ') }}){% endmacro %}
{% macro spark__first_by(expr, order_cols) %}min_by({{ expr }}, struct({{ order_cols | join(', ') }})){% endmacro %}

{% macro list_by(expr, order_cols) %}{{ return(adapter.dispatch('list_by')(expr, order_cols)) }}{% endmacro %}
{% macro default__list_by(expr, order_cols) %}list({{ expr }} ORDER BY {{ order_cols | join(', ') }}){% endmacro %}
{% macro spark__list_by(expr, order_cols) -%}
transform(array_sort(collect_list(struct({{ order_cols | join(', ') }}, {{ expr }} AS list_value))), x -> x.list_value)
{%- endmacro %}

{% macro distinct_codes(expr) %}{{ return(adapter.dispatch('distinct_codes')(expr)) }}{% endmacro %}
{% macro default__distinct_codes(expr) %}string_agg(DISTINCT {{ expr }}, ', ' ORDER BY {{ expr }}){% endmacro %}
{% macro spark__distinct_codes(expr) %}array_join(array_sort(collect_set({{ expr }})), ', '){% endmacro %}

-- One row per list element.
{% macro unnest_list(expr) %}{{ return(adapter.dispatch('unnest_list')(expr)) }}{% endmacro %}
{% macro default__unnest_list(expr) %}unnest({{ expr }}){% endmacro %}
{% macro spark__unnest_list(expr) %}explode({{ expr }}){% endmacro %}
