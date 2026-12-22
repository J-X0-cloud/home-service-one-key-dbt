-- What the office manager clears: each held pair, the rule that held it, and the facts on both sides.
with clients as (select * from {{ ref('stg_jobber__clients') }}),
phones as (
    select client_id, {{ dbt.listagg('phone_e164', "', '", "order by phone_e164") }} as phones
    from {{ ref('stg_jobber__client_phones') }} where phone_e164 is not null group by client_id
),
calls_by_phone as (
    select phone_e164, count(*) as n_calls, max(caller_id_name) as caller_id_name, min(start_time_local) as first_call_at
    from {{ ref('stg_callrail__calls') }} where phone_e164 is not null group by phone_e164
),
jobs as (select client_id, count(*) as n_jobs from {{ ref('stg_jobber__jobs') }} group by client_id),
side as (
    select concat('c:', c.client_id) as node_id, 'Jobber client' as kind, c.client_id as record_id,
           concat(c.first_name, ' ', c.last_name) as name, ph.phones, c.email_norm as email,
           concat(c.street, ', ', c.postal_code) as address, c.created_at_local as since,
           coalesce(j.n_jobs, 0) as n_jobs, 0 as n_calls, c.notes
    from clients c left join phones ph using (client_id) left join jobs j using (client_id)
    union all
    select concat('p:', k.phone_e164), 'CallRail caller', k.phone_e164, k.caller_id_name, k.phone_e164, null,
           null, k.first_call_at, 0, k.n_calls, ''
    from calls_by_phone k
)
select
    r.pair_id, r.rule, r.evidence,
    a.kind as a_kind, a.record_id as a_id, a.name as a_name, a.phones as a_phones, a.email as a_email, a.address as a_address,
    a.since as a_since, a.n_jobs as a_jobs, a.n_calls as a_calls, a.notes as a_notes,
    b.kind as b_kind, b.record_id as b_id, b.name as b_name, b.phones as b_phones, b.email as b_email, b.address as b_address,
    b.since as b_since, b.n_jobs as b_jobs, b.n_calls as b_calls, b.notes as b_notes,
    r.customer_key_a, r.customer_key_b,
    'held_for_review' as status
from {{ ref('int_review_pairs') }} r
join side a on a.node_id = r.node_a
join side b on b.node_id = r.node_b
