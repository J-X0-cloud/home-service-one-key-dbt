-- One row per Jobber job (GraphQL Job: jobNumber, jobStatus, createdAt, startAt, total, client).
select
    cast(id as {{ dbt.type_string() }})        as job_id,
    jobNumber                                  as job_number,
    cast(client_id as {{ dbt.type_string() }}) as client_id,
    title,
    {{ job_type('title') }} as job_type,
    jobStatus                                  as job_status,
    createdAt                                  as created_at_local,
    {{ epoch_seconds('createdAt') }}           as created_epoch,
    total
from {{ ref('raw_jobber__jobs') }}
