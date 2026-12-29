-- Leads on the unified customer key.
with keyed_calls as (
    select call_id, customer_key as lead_key, call_epoch, local_month, answered, tagged_booked
    from {{ ref('map_call_customer') }}
    where not is_not_a_lead
),
keyed_jobs as (
    select j.job_id, m.customer_key as lead_key, j.created_epoch, j.job_type
    from {{ ref('stg_jobber__jobs') }} j
    join {{ ref('map_client_customer') }} m using (client_id)
)
{{ leads_from('keyed_calls', 'keyed_jobs') }}
