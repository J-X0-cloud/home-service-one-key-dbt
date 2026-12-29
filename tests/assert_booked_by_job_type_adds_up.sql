-- The booked leads by job type must add up to the booking rate's own booked leads, and the window shown for a type
-- must be the one its leads were booked with. Both methods. Any row returned is a difference.
with leads as (
    select 'phone_only' as method, booked_job_type as job_type, booked_job_window_days as days
    from {{ ref('fct_leads_phone_only') }} where is_booked
    union all
    select 'one_customer_key', booked_job_type, booked_job_window_days from {{ ref('fct_leads') }} where is_booked
),
by_type as (
    select method, sum(booked_leads) as booked_leads from {{ ref('mart_booked_by_job_type') }} group by method
)
select r.method, 'all' as job_type, r.booked_leads as expected, t.booked_leads as shown
from {{ ref('mart_booking_rate') }} r
left join by_type t on t.method = r.method
where r.period = 'all' and (t.booked_leads is null or t.booked_leads <> r.booked_leads)
union all
select distinct l.method, l.job_type, l.days, m.window_days
from leads l
left join {{ ref('mart_booked_by_job_type') }} m on m.method = l.method and m.job_type = l.job_type
where m.window_days is null or m.window_days <> l.days
