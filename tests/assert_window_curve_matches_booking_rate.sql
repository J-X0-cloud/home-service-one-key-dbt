-- The curve's row at the current booked_window_days must equal mart_booking_rate, lead for lead.
-- Returns a row when they differ, or when the curve has no row for the current window.
with curve as (
    select leads, booked_leads from {{ ref('mart_booking_window_curve') }} where is_current_window
),
rate as (
    select leads, booked_leads from {{ ref('mart_booking_rate') }}
    where method = 'one_customer_key' and period = 'all'
)
select r.leads as rate_leads, r.booked_leads as rate_booked, c.leads as curve_leads, c.booked_leads as curve_booked
from rate r
left join curve c on true
where c.leads is null or c.leads <> r.leads or c.booked_leads <> r.booked_leads
