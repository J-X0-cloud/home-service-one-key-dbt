-- A pair held for review must still be two customers.
select pair_id from {{ ref('review_queue') }} where customer_key_a = customer_key_b
