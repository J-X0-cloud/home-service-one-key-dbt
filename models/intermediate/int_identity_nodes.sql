-- Every thing that can belong to a customer: a phone number, a Jobber client, or a call with no usable number.
select distinct concat('p:', phone_e164) as node_id, 'phone' as node_type from {{ ref('stg_callrail__calls') }} where phone_e164 is not null
union distinct
select distinct concat('p:', phone_e164), 'phone' from {{ ref('stg_jobber__client_phones') }} where phone_e164 is not null
union distinct
select concat('c:', client_id), 'jobber_client' from {{ ref('stg_jobber__clients') }}
union distinct
select concat('x:', call_id), 'call_without_number' from {{ ref('stg_callrail__calls') }} where phone_e164 is null
