-- Every lead in the shop, checked again from the raw titles with the client's rule written out here: a repair within
-- 2 days of the last call, an install within 14, anything else (a title with neither word, or both) within the
-- default. Shares no window or job type code with the models, so a change to which words make a type is made here too.
-- Returns each lead whose booked flag is wrong, so a wrong window shows which leads it moved.
with titled as (
    select id, client_id,
           concat(' ', {{ regex_replace_all("lower(coalesce(title, ''))", '[^a-z0-9]+', ' ') }}) as words
    from {{ ref('raw_jobber__jobs') }}
),
job as (
    select
        m.customer_key as lead_key, s.created_epoch,
        case
            when r.words like '% repair%' and r.words like '% install%' then {{ var('booked_window_days') }}
            when r.words like '% repair%' then 2
            when r.words like '% install%' then 14
            else {{ var('booked_window_days') }}
        end as days
    from titled r
    join {{ ref('stg_jobber__jobs') }} s on s.job_id = r.id
    join {{ ref('map_client_customer') }} m on m.client_id = r.client_id
),
expected as (
    select l.lead_id, count(j.lead_key) > 0 as should_be_booked
    from {{ ref('fct_leads') }} l
    left join job j
      on j.lead_key = l.lead_key
     and j.created_epoch between l.first_call_epoch and l.last_call_epoch + j.days * 86400
    group by l.lead_id
)
select l.lead_id, l.is_booked, e.should_be_booked, l.booked_job_id, l.booked_job_type, l.booked_job_window_days
from {{ ref('fct_leads') }} l
join expected e on e.lead_id = l.lead_id
where l.is_booked <> e.should_be_booked
