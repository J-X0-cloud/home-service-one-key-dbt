-- Every Jobber client with exactly one customer_key.
select j.client_id, j.first_name, j.last_name, j.street, j.postal_code, j.email_norm, j.created_at_local, c.customer_key
from {{ ref('stg_jobber__clients') }} j
join {{ ref('int_identity_components') }} c on c.node_id = concat('c:', j.client_id)
