{# Small cross-database helpers. Each has a default (BigQuery / ANSI) version and a DuckDB version,
   so the models stay the same on both. #}

{% macro regex_replace_all(expr, pattern, replacement) -%}
  {{ return(adapter.dispatch('regex_replace_all', 'one_key')(expr, pattern, replacement)) }}
{%- endmacro %}
{% macro default__regex_replace_all(expr, pattern, replacement) -%}
  regexp_replace({{ expr }}, r'{{ pattern }}', '{{ replacement }}')
{%- endmacro %}
{% macro duckdb__regex_replace_all(expr, pattern, replacement) -%}
  regexp_replace({{ expr }}, '{{ pattern }}', '{{ replacement }}', 'g')
{%- endmacro %}

{% macro edit_distance(a, b) -%}
  {{ return(adapter.dispatch('edit_distance', 'one_key')(a, b)) }}
{%- endmacro %}
{% macro default__edit_distance(a, b) -%} edit_distance({{ a }}, {{ b }}) {%- endmacro %}
{% macro duckdb__edit_distance(a, b) -%} levenshtein({{ a }}, {{ b }}) {%- endmacro %}

{# Seconds since 1970 (UTC) from an ISO-8601 string with an offset, e.g. 2026-09-01T10:55:00-04:00 #}
{% macro epoch_seconds(expr) -%}
  {{ return(adapter.dispatch('epoch_seconds', 'one_key')(expr)) }}
{%- endmacro %}
{% macro default__epoch_seconds(expr) -%} unix_seconds(timestamp({{ expr }})) {%- endmacro %}
{% macro duckdb__epoch_seconds(expr) -%} cast(epoch(cast({{ expr }} as timestamptz)) as bigint) {%- endmacro %}

{# True when a CallRail tags value carries this exact tag. Tags arrive comma separated in the landing table,
   so "Not Booked" never counts as "Booked". #}
{% macro has_tag(expr, tag) -%}
  {{ return(adapter.dispatch('has_tag', 'one_key')(expr, tag)) }}
{%- endmacro %}
{% macro default__has_tag(expr, tag) -%}
  exists(select 1 from unnest(split(lower(coalesce({{ expr }}, '')), ',')) as t where trim(t) = '{{ tag }}')
{%- endmacro %}
{% macro duckdb__has_tag(expr, tag) -%}
  list_contains(string_split(regexp_replace(trim(lower(coalesce({{ expr }}, ''))), '\\s*,\\s*', ',', 'g'), ','), '{{ tag }}')
{%- endmacro %}

{# Phone to E.164 (+1XXXXXXXXXX). Strips an extension ("x12", "ext. 3"), keeps digits,
   drops a leading US 1. Anything that is not 10 digits after that becomes null. #}
{% macro normalize_phone(expr) -%}
  {%- set no_ext = regex_replace_all("lower(coalesce(" ~ expr ~ ", ''))", '\\s*(ext\\.?|x)\\s*[0-9]+\\s*$', '') -%}
  {%- set digits = regex_replace_all(no_ext, '[^0-9]', '') -%}
  case
    when length({{ digits }}) = 10 then concat('+1', {{ digits }})
    when length({{ digits }}) = 11 and substr({{ digits }}, 1, 1) = '1' then concat('+', {{ digits }})
    else null
  end
{%- endmacro %}

{# lower case, letters and single spaces only #}
{% macro normalize_text(expr) -%}
  trim({{ regex_replace_all(regex_replace_all("lower(coalesce(" ~ expr ~ ", ''))", '[^a-z0-9 ]', ''), ' +', ' ') }})
{%- endmacro %}

{% macro customer_key(label) -%}
  concat('cust_', substr({{ dbt.hash(label) }}, 1, 12))
{%- endmacro %}
