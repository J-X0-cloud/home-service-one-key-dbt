{# The booked window, by job type. Every model that needs a window or a job type gets it here,
   and the numbers themselves live in dbt_project.yml. #}

{# A window has to be a whole number of days. Without this, "7d" or an empty value would quietly become 0 days. #}
{% macro whole_days(value, setting) %}
  {% if value is not integer or value < 0 %}
    {{ exceptions.raise_compiler_error(setting ~ " must be a whole number of days, not '" ~ value ~ "'.") }}
  {% endif %}
  {{ return(value) }}
{% endmacro %}

{% macro default_window_days() %}{{ return(whole_days(var('booked_window_days'), 'booked_window_days')) }}{% endmacro %}

{# {'repair': 2, 'install': 14}, checked: a type with a window but no title words would never match a job. #}
{% macro typed_windows() %}
  {% set windows = var('booked_window_days_by_job_type') or {} %}
  {% set words = var('job_type_title_words') %}
  {% for job_type in windows %}
    {% if job_type == 'other' or job_type not in words %}
      {{ exceptions.raise_compiler_error("booked_window_days_by_job_type has '" ~ job_type ~ "', which is not a type in job_type_title_words. Use booked_window_days for every other job.") }}
    {% endif %}
    {% do whole_days(windows[job_type], 'booked_window_days_by_job_type.' ~ job_type) %}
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
    {% for w in words %}
      {% set word = modules.re.sub('[^a-z0-9]+', ' ', w | lower) | trim %}
      {% if not word %}{{ exceptions.raise_compiler_error("job_type_title_words." ~ type ~ " has an empty word, which would match every title.") }}{% endif %}
      {% do likes.append(clean ~ " like '% " ~ word ~ "%'") %}
    {% endfor %}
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
  case {{ job_type }} {% for type, days in windows.items() %}when '{{ type }}' then {{ days }} {% endfor %}else {{ default_window_days() }} end
  {% else %}
  {{ default_window_days() }}
  {% endif %}
{% endmacro %}

{# The longest window any job can still land in: until it has passed, a missing job may only be late. #}
{% macro longest_booked_window_days() %}
  {{ return(([default_window_days()] + (typed_windows().values() | list)) | max) }}
{% endmacro %}

{# "repair 2, install 14, other 7", to sit beside a rate. #}
{% macro booked_windows_label() %}
  {% set parts = [] %}
  {% for type, days in typed_windows().items() %}{% do parts.append(type ~ ' ' ~ days) %}{% endfor %}
  {% do parts.append('other ' ~ default_window_days()) %}
  {{ return(parts | join(', ')) }}
{% endmacro %}
