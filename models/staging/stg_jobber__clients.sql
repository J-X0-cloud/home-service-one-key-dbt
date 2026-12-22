-- One row per Jobber client (GraphQL Client: firstName, lastName, emails, billingAddress).
select
    cast(id as {{ dbt.type_string() }})                as client_id,
    firstName                                          as first_name,
    lastName                                           as last_name,
    {{ normalize_text('firstName') }}                  as first_norm,
    {{ normalize_text('lastName') }}                   as last_norm,
    concat({{ normalize_text('firstName') }}, ' ', {{ normalize_text('lastName') }}) as full_name_norm,
    nullif(lower(trim(coalesce(email, ''))), '')       as email_norm,
    billingAddress_street1                             as street,
    cast(billingAddress_postalCode as {{ dbt.type_string() }}) as postal_code,
    concat({{ normalize_text('billingAddress_street1') }}, '|', cast(billingAddress_postalCode as {{ dbt.type_string() }})) as address_key,
    createdAt                                          as created_at_local,
    {{ epoch_seconds('createdAt') }}                   as created_epoch,
    coalesce(notes, '')                                as notes
from {{ ref('raw_jobber__clients') }}
