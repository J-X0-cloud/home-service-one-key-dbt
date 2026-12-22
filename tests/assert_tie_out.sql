-- Every number on the page ties back to source rows. Any row returned is a break.
with t as (select * from {{ ref('mart_tie_out') }})
select 'calls = not a lead + lead calls' as check_name from t where source_calls <> not_a_lead_calls + lead_calls
union all select 'every call keyed' from t where calls_with_key <> source_calls
union all select 'every lead call in exactly one unified lead' from t where calls_in_leads_unified <> lead_calls
union all select 'every lead call in exactly one phone-only lead' from t where calls_in_leads_phone_only <> lead_calls
union all select 'unified leads = booked + not booked' from t where leads_unified <> booked_unified + not_booked_unified
union all select 'booked leads <= Jobber jobs that booked them' from t where booked_unified > jobs_booking_a_lead_unified
union all select 'every Jobber client keyed' from t where clients_with_key <> jobber_clients
union all select 'booking rate rows match the leads table' from t
  where leads_unified <> (select leads from {{ ref('mart_booking_rate') }} where method = 'one_customer_key' and period = 'all')
     or booked_unified <> (select booked_leads from {{ ref('mart_booking_rate') }} where method = 'one_customer_key' and period = 'all')
union all select 'monthly rows sum to the total' from t
  where leads_unified <> (select sum(leads) from {{ ref('mart_booking_rate') }} where method = 'one_customer_key' and period <> 'all')
