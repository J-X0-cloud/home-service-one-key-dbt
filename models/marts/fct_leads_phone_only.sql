-- The "before": the same lead and booking rules, but a customer is just a phone number.
-- A job counts for a caller only when its Jobber client has that exact number on file.
with keyed_calls as (
    select call_id, coalesce(phone_e164, concat('x:', call_id)) as lead_key, call_epoch, local_month, answered, tagged_booked
    from {{ ref('stg_callrail__calls') }}
    where not is_not_a_lead
),
keyed_jobs as (
    select j.job_id, p.phone_e164 as lead_key, j.created_epoch, j.job_type
    from {{ ref('stg_jobber__jobs') }} j
    join {{ ref('stg_jobber__client_phones') }} p using (client_id)
    where p.phone_e164 is not null
)
{{ leads_from('keyed_calls', 'keyed_jobs') }}
