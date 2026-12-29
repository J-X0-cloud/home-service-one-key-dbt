-- The booked leads by job type must add up to the booking rate's own booked leads, for both methods.
with by_type as (
    select method, sum(booked_leads) as booked_leads from {{ ref('mart_booked_by_job_type') }} group by method
)
select r.method, r.booked_leads as rate_booked, t.booked_leads as by_type_booked
from {{ ref('mart_booking_rate') }} r
left join by_type t on t.method = r.method
where r.period = 'all' and (t.booked_leads is null or t.booked_leads <> r.booked_leads)
