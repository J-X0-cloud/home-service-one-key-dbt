{# Turns keyed calls into leads and decides which leads booked.
   keyed_calls: (call_id, lead_key, call_epoch, local_month, answered, tagged_booked) for lead calls only
   keyed_jobs:  (job_id, lead_key, created_epoch)
   A lead is one customer's run of calls; a gap over new_lead_gap_days starts a new one.
   A lead is booked when a Jobber job for the same key is created from its first call
   up to booked_window_days after its last call. #}
{% macro leads_from(keyed_calls, keyed_jobs) %}
{% set window_s = var('booked_window_days') | int * 86400 %}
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
matched as (
    select l.lead_id, min(j.job_id) as booked_job_id, min(j.created_epoch) as booked_job_epoch
    from leads l
    join {{ keyed_jobs }} j
      on j.lead_key = l.lead_key
     and j.created_epoch >= l.first_call_epoch
     and j.created_epoch <= l.last_call_epoch + {{ window_s }}
    group by l.lead_id
)
select
    l.*,
    m.booked_job_id,
    m.booked_job_epoch,
    m.booked_job_id is not null as is_booked,
    {{ var('booked_window_days') }} as booked_window_days
from leads l
left join matched m using (lead_id)
{% endmacro %}
