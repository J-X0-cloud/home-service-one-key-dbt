-- The audit trail the write step appends to. This run only proposes, so every row is a "proposed" event.
select
    change_id,
    'proposed' as event,
    'dbt build' as actor,
    '{{ run_started_at.strftime("%Y-%m-%dT%H:%M:%SZ") }}' as event_at,
    concat('merge ', from_client_id, ' into ', into_client_id, ' (', rules, ')') as detail,
    cast(null as {{ dbt.type_string() }}) as approved_by,
    cast(null as {{ dbt.type_string() }}) as executed_at
from {{ ref('proposed_changes') }}
