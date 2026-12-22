-- One row per customer across CallRail and Jobber.
with nodes as (select * from {{ ref('int_identity_components') }})
select
    customer_key,
    sum(case when node_type = 'jobber_client' then 1 else 0 end)       as n_jobber_clients,
    sum(case when node_type = 'phone' then 1 else 0 end)               as n_phones,
    sum(case when node_type = 'call_without_number' then 1 else 0 end) as n_calls_without_number,
    min(case when node_type = 'jobber_client' then node_id end)        as first_client_node
from nodes
group by customer_key
