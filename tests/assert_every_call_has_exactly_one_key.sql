-- Fails if any CallRail call has no customer_key or more than one.
select s.call_id, count(m.customer_key) as n_keys
from {{ ref('stg_callrail__calls') }} s
left join {{ ref('map_call_customer') }} m using (call_id)
group by s.call_id
having count(m.customer_key) <> 1
