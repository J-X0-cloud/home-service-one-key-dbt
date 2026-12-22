-- A longer window can only book the same leads or more. Any row returned is a day where the curve went down.
with c as (
    select window_days, booked_leads, lag(booked_leads) over (order by window_days) as prev_booked
    from {{ ref('mart_booking_window_curve') }}
)
select window_days, booked_leads, prev_booked from c where booked_leads < prev_booked
