select s.client_id, count(m.customer_key) as n_keys
from {{ ref('stg_jobber__clients') }} s
left join {{ ref('map_client_customer') }} m using (client_id)
group by s.client_id
having count(m.customer_key) <> 1
