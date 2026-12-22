-- Same name, different address: different customers. Listed so nobody "fixes" them by hand.
with c as (select * from {{ ref('map_client_customer') }})
select a.client_id as a_id, b.client_id as b_id,
       concat(a.first_name, ' ', a.last_name) as name,
       concat(a.street, ', ', a.postal_code) as a_address, concat(b.street, ', ', b.postal_code) as b_address,
       'same_name_different_address' as rule
from c a join c b
  on lower(a.first_name) = lower(b.first_name) and lower(a.last_name) = lower(b.last_name)
 and a.client_id < b.client_id and a.customer_key <> b.customer_key
