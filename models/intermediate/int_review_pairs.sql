-- Held for a person, never merged: candidate pairs that are still two customers after the strong rules
-- (and after any merges the office already approved).
select p.pair_id, p.node_a, p.node_b, p.rule, p.evidence,
       ca.customer_key as customer_key_a, cb.customer_key as customer_key_b
from {{ ref('int_review_pairs_base') }} p
join {{ ref('int_identity_components') }} ca on ca.node_id = p.node_a
join {{ ref('int_identity_components') }} cb on cb.node_id = p.node_b
where ca.customer_key <> cb.customer_key
