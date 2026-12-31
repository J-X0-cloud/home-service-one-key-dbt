-- Calls the office tagged Booked in CallRail whose lead has no Jobber job once every window has passed.
-- With no job there is no job type yet, so it waits out the longest window before it calls a job missing.
{% set longest = longest_booked_window_days() %}
with as_of as (select max(call_epoch) as as_of_epoch from {{ ref('stg_callrail__calls') }})
select l.lead_id, l.booked_tag_call_id as call_id, l.lead_key as customer_key, l.lead_month,
       l.n_calls, {{ longest }} as waited_days
from {{ ref('fct_leads') }} l cross join as_of
where l.has_booked_tag and not l.is_booked
  and l.last_call_epoch + {{ longest }} * 86400 < as_of.as_of_epoch
