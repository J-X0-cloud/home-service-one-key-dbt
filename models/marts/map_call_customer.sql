-- Every CallRail call with exactly one customer_key.
select
    k.call_id, k.phone_e164, k.caller_id_name, k.is_not_a_lead, k.answered, k.tagged_booked,
    k.call_epoch, k.local_month, k.start_time_local,
    c.customer_key,
    c.node_id as matched_node
from {{ ref('stg_callrail__calls') }} k
join {{ ref('int_identity_components') }} c
  on c.node_id = case when k.phone_e164 is null then concat('x:', k.call_id) else concat('p:', k.phone_e164) end
