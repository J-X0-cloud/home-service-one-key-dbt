{# The booked window, by job type. Every model that needs a window or a job type gets it here,
   and the numbers themselves live in dbt_project.yml. #}

{# {'repair': 2, 'install': 14}, checked: a type with a window but no title words would never match a job. #}
{% macro typed_windows() %}
  {% set windows = var('booked_window_days_by_job_type') or {} %}
  {% set words = var('job_type_title_words') %}
  {% for job_type in windows %}
    {% if job_type == 'other' or job_type not in words %}
      {{ exceptions.raise_compiler_error("booked_window_days_by_job_type has '" ~ job_type ~ "', which is not a type in job_type_title_words. Use booked_window_days for every other job.") }}
    {% endif %}
  {% endfor %}
  {{ return(windows) }}
{% endmacro %}

{# The job's type from its title. Punctuation counts as a space, so "AC-Repair" and "Repair/tune-up" are repairs,
   and a word has to start with the type's word, so "Uninstall" is not an install. #}
{% macro job_type(title) %}
  {% set clean = "concat(' ', " ~ regex_replace_all("lower(coalesce(" ~ title ~ ", ''))", '[^a-z0-9]+', ' ') ~ ")" %}
  {% set fits = {} %}
  {% for type, words in var('job_type_title_words').items() %}
    {% set likes = [] %}
    {% for w in words %}{% do likes.append(clean ~ " like '% " ~ (w | lower) ~ "%'") %}{% endfor %}
    {% do fits.update({type: '(' ~ likes | join(' or ') ~ ')'}) %}
  {% endfor %}
  case
    when {% for f in fits.values() %}case when {{ f }} then 1 else 0 end{% if not loop.last %} + {% endif %}{% endfor %} <> 1 then 'other'
    {% for type, f in fits.items() %}
    when {{ f }} then '{{ type }}'
    {% endfor %}
  end
{% endmacro %}

{# The number of days a job of this type has to land in. #}
{% macro booked_window_days_for(job_type) %}
  {% set windows = typed_windows() %}
  {% if windows %}
  case {{ job_type }} {% for type, days in windows.items() %}when '{{ type }}' then {{ days | int }} {% endfor %}else {{ var('booked_window_days') | int }} end
  {% else %}
  {{ var('booked_window_days') | int }}
  {% endif %}
{% endmacro %}

{# The longest window any job can still land in: until it has passed, a missing job may only be late. #}
{% macro longest_booked_window_days() %}
  {{ return(([var('booked_window_days') | int] + (typed_windows().values() | map('int') | list)) | max) }}
{% endmacro %}

{# "repair 2, install 14, other 7", to sit beside a rate. #}
{% macro booked_windows_label() %}
  {% set parts = [] %}
  {% for type, days in typed_windows().items() %}{% do parts.append(type ~ ' ' ~ days) %}{% endfor %}
  {% do parts.append('other ' ~ var('booked_window_days')) %}
  {{ return(parts | join(', ')) }}
{% endmacro %}
