-- The curve's row at the current booked_window_days must equal mart_booking_rate, lead for lead.
-- Returns a row when they differ, or when the curve has no row for the current window.
with rate as (
    select leads, booked_leads from {{ ref('mart_booking_rate') }}
    where method = 'one_customer_key' and period = 'all'
),
curve as (
    select leads, booked_leads from {{ ref('mart_booking_window_curve') }} where is_current_window
),
compared as (
    select
        (select leads from rate) as rate_leads,
        (select booked_leads from rate) as rate_booked,
        (select leads from curve) as curve_leads,
        (select booked_leads from curve) as curve_booked
)
select * from compared
where curve_leads is null or rate_leads is null or curve_leads <> rate_leads or curve_booked <> rate_booked
