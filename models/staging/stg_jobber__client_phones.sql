-- Client.phones flattened: one row per client phone.
select
    cast(client_id as {{ dbt.type_string() }})  as client_id,
    number                                      as phone_raw,
    {{ normalize_phone('number') }}             as phone_e164,
    description,
    lower(cast("primary" as {{ dbt.type_string() }})) = 'true' as is_primary
from {{ ref('raw_jobber__client_phones') }}
