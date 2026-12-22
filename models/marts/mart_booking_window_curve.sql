-- Booking rate on the one customer key at every booked window from 0 to 30 days, so the window can be picked from
-- the data instead of assumed. Same leads and same job rule as fct_leads: a lead is booked at a window when a Jobber
-- job for its customer is created from its first call up to that many days after its last call. Only the window moves.
{% set max_days = [30, var('booked_window_days') | int] | max %}
with leads as (
    select lead_id, lead_key, first_call_epoch, last_call_epoch from {{ ref('fct_leads') }}
),
lead_count as (
    select count(*) as leads from leads
),
keyed_jobs as (
    select m.customer_key as lead_key, j.created_epoch
    from {{ ref('stg_jobber__jobs') }} j
    join {{ ref('map_client_customer') }} m using (client_id)
),
first_job as (
    -- The earliest job on or after the lead's first call. If it falls outside a window, every later job does too,
    -- so the lead is booked at a window exactly when this job lands inside it.
    select l.lead_id, min(j.created_epoch) - l.last_call_epoch as seconds_after_last_call
    from leads l
    join keyed_jobs j
      on j.lead_key = l.lead_key
     and j.created_epoch >= l.first_call_epoch
    group by l.lead_id, l.last_call_epoch
),
first_window as (
    -- the shortest whole-day window that books each lead (0 when the job came before the last call)
    select greatest(cast(ceil(seconds_after_last_call / 86400.0) as {{ dbt.type_int() }}), 0) as window_days
    from first_job
),
newly_booked as (
    select window_days, count(*) as leads_added from first_window group by window_days
),
windows as (
    {% for d in range(0, max_days + 1) %}
    select {{ d }} as window_days{% if not loop.last %} union all{% endif %}
    {% endfor %}
),
curve as (
    -- a lead booked at a window stays booked at every longer one, so booked leads are a running sum
    select
        w.window_days,
        c.leads,
        sum(coalesce(n.leads_added, 0)) over (order by w.window_days rows between unbounded preceding and current row)
            as booked_leads
    from windows w
    cross join lead_count c
    left join newly_booked n on n.window_days = w.window_days
)
select
    window_days,
    leads,
    booked_leads,
    round(1.0 * booked_leads / nullif(leads, 0), 4) as booking_rate,
    -- leads that only count as booked once the window is this many days instead of one day fewer (null at 0)
    booked_leads - lag(booked_leads) over (order by window_days) as added_vs_previous_day,
    window_days = {{ var('booked_window_days') | int }} as is_current_window
from curve
