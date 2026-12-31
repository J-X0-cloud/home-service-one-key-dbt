-- Every job in stg_jobber__jobs and every lead, on the customer key and on the phone number alone, checked again from
-- the raw titles with the client's rule written out here: a repair within 2 days of the last call, an install within
-- 14, anything else (a title with neither word, or both) within the default. The rule here uses none of the window or
-- job type code the models use, so a change to which words make a type is made here too.
-- Returns three kinds of row: a job whose type and settings give it another window than the rule does, even when no
-- lead depends on it; a lead that booked on a job with the wrong window; a lead whose booked flag is wrong.
with titled as (
    select id, client_id,
           concat(' ', {{ regex_replace_all("lower(coalesce(title, ''))", '[^a-z0-9]+', ' ') }}) as words
    from {{ ref('raw_jobber__jobs') }}
),
job as (
    select
        s.job_id, s.client_id, s.created_epoch, s.job_type,
        {{ booked_window_days_for('s.job_type') }} as model_days,
        case
            when r.words like '% repair%' and r.words like '% install%' then {{ var('booked_window_days') }}
            when r.words like '% repair%' then 2
            when r.words like '% install%' then 14
            else {{ var('booked_window_days') }}
        end as days
    from titled r
    join {{ ref('stg_jobber__jobs') }} s on s.job_id = r.id
),
keyed_job as (
    select 'one_customer_key' as method, m.customer_key as lead_key, j.created_epoch, j.days
    from job j
    join {{ ref('map_client_customer') }} m on m.client_id = j.client_id
    union all
    select 'phone_only', p.phone_e164, j.created_epoch, j.days
    from job j
    join {{ ref('stg_jobber__client_phones') }} p on p.client_id = j.client_id
    where p.phone_e164 is not null
),
lead_row as (
    {% for method, model in [('one_customer_key', 'fct_leads'), ('phone_only', 'fct_leads_phone_only')] %}
    select '{{ method }}' as method, lead_id, lead_key, first_call_epoch, last_call_epoch,
           is_booked, booked_job_id, booked_job_type, booked_job_window_days
    from {{ ref(model) }}
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
),
expected as (
    select l.method, l.lead_id, count(j.lead_key) > 0 as should_be_booked
    from lead_row l
    left join keyed_job j
      on j.method = l.method
     and j.lead_key = l.lead_key
     and j.created_epoch between l.first_call_epoch and l.last_call_epoch + j.days * 86400
    group by l.method, l.lead_id
)
select 'window of a job' as wrong, 'both' as method, job_id as id, job_type,
       cast(model_days as {{ dbt.type_string() }}) as in_the_models, cast(days as {{ dbt.type_string() }}) as by_the_rule
from job
where model_days <> days
union all
select 'window a lead booked with', l.method, l.lead_id, l.booked_job_type,
       cast(l.booked_job_window_days as {{ dbt.type_string() }}), cast(j.days as {{ dbt.type_string() }})
from lead_row l
join job j on j.job_id = l.booked_job_id
where l.booked_job_window_days <> j.days
union all
select 'booked flag of a lead', l.method, l.lead_id, l.booked_job_type,
       cast(l.is_booked as {{ dbt.type_string() }}), cast(e.should_be_booked as {{ dbt.type_string() }})
from lead_row l
join expected e on e.method = l.method and e.lead_id = l.lead_id
where l.is_booked <> e.should_be_booked
