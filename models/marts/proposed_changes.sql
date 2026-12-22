-- Narrow writes, proposed only. Where the strong rules put two or more Jobber clients under one customer,
-- propose merging the newer record into the oldest one. Nothing here is executed.
with c as (select * from {{ ref('map_client_customer') }}),
ranked as (
    select *, row_number() over (partition by customer_key order by created_at_local, client_id) as rn,
           count(*) over (partition by customer_key) as n
    from c
),
survivor as (select customer_key, client_id as into_client_id from ranked where rn = 1 and n > 1),
edges as (select * from {{ ref('int_identity_edges') }})
select
    {{ dbt.hash("concat(r.client_id, '>', s.into_client_id)") }} as change_id,
    'jobber' as target_system,
    'merge_client' as action,
    r.client_id as from_client_id,
    s.into_client_id,
    r.customer_key,
    (select {{ dbt.listagg('distinct e.rule', "', '", "order by e.rule") }} from edges e
      where e.node_a in (concat('c:', r.client_id), concat('c:', s.into_client_id))
         or e.node_b in (concat('c:', r.client_id), concat('c:', s.into_client_id))) as rules,
    'proposed' as status,
    true as needs_approval
from ranked r join survivor s using (customer_key)
where r.rn > 1
