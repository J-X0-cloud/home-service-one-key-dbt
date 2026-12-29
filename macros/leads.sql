{# Turns keyed calls into leads and decides which leads booked.
   keyed_calls: (call_id, lead_key, call_epoch, local_month, answered, tagged_booked) for lead calls only
   keyed_jobs:  (job_id, lead_key, created_epoch, job_type)
   A lead is one customer's run of calls; a gap over new_lead_gap_days starts a new one.
   A lead is booked when a Jobber job for the same key is created from its first call up to that job's own
   window after its last call (macros/booked_window.sql). Every job is checked, not only the first: a repair that
   came too late does not hide an install that came in time. The booking job is the earliest one inside its window. #}
{% macro leads_from(keyed_calls, keyed_jobs) %}
{% set gap_s = var('new_lead_gap_days') | int * 86400 %}
, ordered as (
    select *, lag(call_epoch) over (partition by lead_key order by call_epoch, call_id) as prev_epoch
    from {{ keyed_calls }}
),
flagged as (
    select *, case when prev_epoch is null or call_epoch - prev_epoch > {{ gap_s }} then 1 else 0 end as starts_lead
    from ordered
),
numbered as (
    select *, sum(starts_lead) over (partition by lead_key order by call_epoch, call_id
                                     rows between unbounded preceding and current row) as lead_seq
    from flagged
),
leads as (
    select
        lead_key, lead_seq,
        concat(lead_key, '#', cast(lead_seq as {{ dbt.type_string() }})) as lead_id,
        min(call_epoch)  as first_call_epoch,
        max(call_epoch)  as last_call_epoch,
        min(local_month) as lead_month,
        count(*)         as n_calls,
        sum(case when answered then 1 else 0 end) as n_answered,
        max(case when tagged_booked then 1 else 0 end) = 1 as has_booked_tag,
        min(call_id)     as first_call_id,
        max(case when tagged_booked then call_id end) as booked_tag_call_id
    from numbered
    group by lead_key, lead_seq
),
jobs_with_window as (
    select job_id, lead_key, created_epoch, job_type, {{ booked_window_days_for('job_type') }} as window_days
    from {{ keyed_jobs }}
),
matched as (
    select l.lead_id, j.job_id, j.created_epoch, j.job_type, j.window_days,
           row_number() over (partition by l.lead_id order by j.created_epoch, j.job_id) as job_order
    from leads l
    join jobs_with_window j
      on j.lead_key = l.lead_key
     and j.created_epoch >= l.first_call_epoch
     and j.created_epoch <= l.last_call_epoch + j.window_days * 86400
)
select
    l.*,
    m.job_id        as booked_job_id,
    m.created_epoch as booked_job_epoch,
    m.job_type      as booked_job_type,
    m.window_days   as booked_job_window_days,
    m.job_id is not null as is_booked
from leads l
left join matched m on m.lead_id = l.lead_id and m.job_order = 1
{% endmacro %}
