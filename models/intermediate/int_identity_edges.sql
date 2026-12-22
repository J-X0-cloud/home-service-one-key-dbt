-- Strong rules only. These edges merge automatically; anything weaker goes to the review queue instead.
with clients as (select * from {{ ref('stg_jobber__clients') }}),
phone_client as (
    select concat('p:', p.phone_e164) as node_a, concat('c:', p.client_id) as node_b, 'same_phone' as rule
    from {{ ref('stg_jobber__client_phones') }} p
    join {{ ref('int_phone_owners') }} o using (phone_e164)
    where p.phone_e164 is not null and not o.is_shared
),
email as (
    select concat('c:', a.client_id), concat('c:', b.client_id), 'same_email'
    from clients a join clients b on a.email_norm = b.email_norm and a.client_id < b.client_id
),
name_address as (
    select concat('c:', a.client_id), concat('c:', b.client_id), 'same_name_same_address'
    from clients a join clients b
      on a.full_name_norm = b.full_name_norm and a.address_key = b.address_key and a.client_id < b.client_id
),
-- A person's decision from the review queue. The pair ids come from int_review_pairs, which is computed from the
-- strong edges only (see review_pairs_base), so an approval never changes which pairs exist.
approved as (
    select r.node_a, r.node_b, 'approved_by_office' as rule
    from {{ ref('review_decisions') }} d
    join {{ ref('int_review_pairs_base') }} r using (pair_id)
    where d.decision = 'merge'
)
select * from phone_client
union all select * from approved
union all select * from email
union all select * from name_address
