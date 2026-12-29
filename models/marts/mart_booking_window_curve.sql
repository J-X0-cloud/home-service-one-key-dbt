-- Booking rate on the one customer key at every default window from 0 to 30 days, so the default can be picked from
-- the data instead of assumed. Same leads and same job rule as fct_leads. Only booked_window_days moves: a job type
-- with its own window (booked_window_days_by_job_type) keeps it on every row.
{% set max_days = [30, var('booked_window_days') | int] | max %}
with leads as (
    select lead_id, lead_key, first_call_epoch, last_call_epoch from {{ ref('fct_leads') }}
),
lead_count as (
    select count(*) as leads from leads
),
keyed_jobs as (
    select m.customer_key as lead_key, j.created_epoch, j.job_type
    from {{ ref('stg_jobber__jobs') }} j
    join {{ ref('map_client_customer') }} m using (client_id)
),
job_window as (
    -- the shortest whole-day default window at which each job books the lead: 0 when it books at any default (it came
    -- before the last call, or its type has its own window and it is inside it), null when no default can help it
    select
        l.lead_id,
        {% set any_day = "greatest(cast(ceil((j.created_epoch - l.last_call_epoch) / 86400.0) as " ~ dbt.type_int() ~ "), 0)" %}
        {% if typed_windows() %}
        case
            {% for type, days in typed_windows().items() %}
            when j.job_type = '{{ type }}' then
                case when j.created_epoch <= l.last_call_epoch + {{ days | int }} * 86400 then 0 end
            {% endfor %}
            else {{ any_day }}
        end
        {% else %}
        {{ any_day }}
        {% endif %} as window_days
    from leads l
    join keyed_jobs j
      on j.lead_key = l.lead_key
     and j.created_epoch >= l.first_call_epoch
),
first_window as (
    -- any one job is enough, so a lead books at the shortest of them
    select lead_id, min(window_days) as window_days
    from job_window
    where window_days is not null
    group by lead_id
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
