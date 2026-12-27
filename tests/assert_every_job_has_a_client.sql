-- A Jobber job whose client is blank or is not in the clients table. The key joins jobs through the client, so such a
-- job would drop out of the booking rate without a word. Each row returned is one of those jobs.
select j.job_id, j.client_id
from {{ ref('stg_jobber__jobs') }} j
left join {{ ref('stg_jobber__clients') }} c on c.client_id = j.client_id
where c.client_id is null or trim(j.client_id) = ''
