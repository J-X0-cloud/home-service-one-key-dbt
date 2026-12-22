-- For each phone on a Jobber client: how many clients hold it, and whether they look like one household.
-- A phone held by clients with different last names or different addresses (a property manager's office line,
-- a landlord) is "shared": it never merges anyone on its own.
select
    phone_e164,
    count(distinct p.client_id)                                  as n_clients,
    count(distinct concat(c.last_norm, '|', c.address_key))      as n_households,
    count(distinct concat(c.last_norm, '|', c.address_key)) > 1  as is_shared
from {{ ref('stg_jobber__client_phones') }} p
join {{ ref('stg_jobber__clients') }} c using (client_id)
where phone_e164 is not null
group by phone_e164
