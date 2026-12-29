-- The booked leads of mart_booking_rate (whole period), split by the type of the job that booked them,
-- with the window that type had. Both methods; the booked leads of one method add up to its booking rate row.
with types as (
    select 'other' as job_type
    {% for type in var('job_type_title_words') %}
    union all select '{{ type }}'
    {% endfor %}
),
windows as (
    select job_type, {{ booked_window_days_for('job_type') }} as window_days from types
),
methods as (
    select 'phone_only' as method union all select 'one_customer_key'
),
jobs as (
    select job_type, count(*) as jobs from {{ ref('stg_jobber__jobs') }} group by job_type
),
booked as (
    select 'phone_only' as method, booked_job_type as job_type, count(*) as booked_leads
    from {{ ref('fct_leads_phone_only') }} where is_booked group by booked_job_type
    union all
    select 'one_customer_key', booked_job_type, count(*)
    from {{ ref('fct_leads') }} where is_booked group by booked_job_type
)
select
    m.method, w.job_type, w.window_days,
    coalesce(j.jobs, 0) as jobber_jobs,
    coalesce(b.booked_leads, 0) as booked_leads
from windows w
cross join methods m
left join jobs j on j.job_type = w.job_type
left join booked b on b.job_type = w.job_type and b.method = m.method
