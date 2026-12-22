-- Calls the office tagged Booked in CallRail whose lead has no Jobber job once the booked window has passed.
{% set window_s = var('booked_window_days') | int * 86400 %}
with as_of as (select max(call_epoch) as as_of_epoch from {{ ref('stg_callrail__calls') }})
select l.lead_id, l.booked_tag_call_id as call_id, l.lead_key as customer_key, l.lead_month,
       l.n_calls, {{ var('booked_window_days') }} as booked_window_days
from {{ ref('fct_leads') }} l cross join as_of
where l.has_booked_tag and not l.is_booked
  and l.last_call_epoch + {{ window_s }} < as_of.as_of_epoch
