-- One row per CallRail call (v3 call object fields). Phone normalized to E.164.
-- CallRail's lead_status is good_lead, not_a_lead, previously_marked_good_lead, or empty when nobody scored the call.
-- Only not_a_lead is left out, so an unscored call still counts as a lead. Any other value gives is_not_a_lead null,
-- and its not_null test (models/schema.yml) stops the build instead of quietly dropping or keeping those calls.
with src as (
    select *, nullif(trim(coalesce(cast(lead_status as {{ dbt.type_string() }}), '')), '') as lead_status_clean
    from {{ ref('raw_callrail__calls') }}
)
select
    cast(id as {{ dbt.type_string() }})                         as call_id,
    customer_phone_number                                        as phone_raw,
    {{ normalize_phone('customer_phone_number') }}               as phone_e164,
    nullif(trim(coalesce(customer_name, '')), '')                as caller_id_name,
    case when upper(coalesce(customer_name, '')) in ('', 'WIRELESS CALLER', 'RESTRICTED', 'TOLL FREE CALLER', 'SPAM RISK')
         then null else {{ normalize_text('customer_name') }} end as caller_name_norm,
    lower(cast(answered as {{ dbt.type_string() }})) = 'true'   as answered,
    lower(cast(first_call as {{ dbt.type_string() }})) = 'true' as first_call,
    lead_status_clean                                            as lead_status,
    case
        when lead_status_clean = 'not_a_lead' then true
        when lead_status_clean is null or lead_status_clean in ('good_lead', 'previously_marked_good_lead') then false
    end                                                          as is_not_a_lead,
    source,
    coalesce(tags, '')                                           as tags,
    {{ has_tag('tags', 'booked') }}                              as tagged_booked,
    start_time                                                   as start_time_local,
    {{ epoch_seconds('start_time') }}                            as call_epoch,
    substr(start_time, 1, 7)                                     as local_month
from src
