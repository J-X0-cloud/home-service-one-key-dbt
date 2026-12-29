-- Booking rate, in the calculator's words: leads that turn into a booked appointment.
-- Both methods, by month and for the whole period. booked_windows says how many days each job type had to land in.
{% set bench = var('benchmark_booking_rate') %}
{# The missed-lead gap: leads x (70% benchmark - booking rate) x close rate x average ticket, all vars in dbt_project.yml. #}
{% set close = var('calculator_close_rate') %}
{% set ticket = var('calculator_avg_ticket') %}
with lead_union as (
    select 'phone_only' as method, lead_month, is_booked from {{ ref('fct_leads_phone_only') }}
    union all
    select 'one_customer_key', lead_month, is_booked from {{ ref('fct_leads') }}
),
by_month as (
    select method, lead_month as period, count(*) as leads,
           sum(case when is_booked then 1 else 0 end) as booked_leads
    from lead_union group by method, lead_month
),
total as (
    select method, 'all' as period, count(*) as leads, sum(case when is_booked then 1 else 0 end) as booked_leads
    from lead_union group by method
),
unioned as (select * from by_month union all select * from total)
select
    method, period, leads, booked_leads,
    leads - booked_leads as leads_not_booked,
    round(1.0 * booked_leads / nullif(leads, 0), 4) as booking_rate,
    {{ bench }} as benchmark_booking_rate,
    greatest(0, round(leads * {{ bench }} - booked_leads, 1)) as leads_short_of_benchmark,
    {{ close }} as calculator_close_rate,
    {{ ticket }} as calculator_avg_ticket,
    round(greatest(0, leads * {{ bench }} - booked_leads) * {{ close }} * {{ ticket }}, 0) as revenue_short_of_benchmark,
    '{{ booked_windows_label() }}' as booked_windows,
    {{ var('booked_window_days') | int }} as default_window_days
from unioned
