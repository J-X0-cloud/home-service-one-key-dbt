-- Candidate pairs that might be one customer but fail the strong rules. Built from staging only, so the pair ids
-- are stable and a person's decision (seed review_decisions) can point at them.
with clients as (select * from {{ ref('stg_jobber__clients') }}),
shared_phone as (
    select concat('c:', a.client_id) as node_a, concat('c:', b.client_id) as node_b,
           'shared_phone_different_households' as rule, a.phone_e164 as evidence
    from {{ ref('stg_jobber__client_phones') }} a
    join {{ ref('stg_jobber__client_phones') }} b on a.phone_e164 = b.phone_e164 and a.client_id < b.client_id
    join {{ ref('int_phone_owners') }} o on o.phone_e164 = a.phone_e164
    where o.is_shared
),
same_address as (
    select concat('c:', a.client_id), concat('c:', b.client_id), 'same_address_name_differs',
           a.address_key
    from clients a join clients b on a.address_key = b.address_key and a.client_id < b.client_id
    where a.full_name_norm <> b.full_name_norm
      and (a.last_norm = b.last_norm or {{ edit_distance('a.full_name_norm', 'b.full_name_norm') }} <= 3)
),
caller_name as (
    -- a caller on a number no Jobber client has, whose caller ID name matches a client
    -- (caller ID shows LAST FIRST, cut to 15 characters)
    select distinct concat('p:', k.phone_e164), concat('c:', c.client_id), 'caller_name_matches_client',
           k.caller_name_norm
    from {{ ref('stg_callrail__calls') }} k
    join clients c
      on k.caller_name_norm in (substr(concat(c.last_norm, ' ', c.first_norm), 1, 15), c.full_name_norm)
    where k.phone_e164 is not null and not k.is_not_a_lead
      and k.phone_e164 not in (select phone_e164 from {{ ref('stg_jobber__client_phones') }} where phone_e164 is not null)
),
all_pairs as (
    select node_a, node_b, rule, min(evidence) as evidence
    from (select * from shared_phone union all select * from same_address union all select * from caller_name) u
    group by node_a, node_b, rule
)
select
    {{ dbt.hash("concat(node_a, '~', node_b, '~', rule)") }} as pair_id,
    node_a, node_b, rule, evidence
from all_pairs
