-- Connected components over the strong edges by repeated min-label passes (plain SQL, runs the same on BigQuery).
-- The last pass's label is kept next to the one before it; tests/assert_labels_converged.sql fails if they differ.
{% set passes = var('label_passes', 10) %}
with recursive_free_edges as (
    select node_a as src, node_b as dst from {{ ref('int_identity_edges') }}
    union all
    select node_b, node_a from {{ ref('int_identity_edges') }}
),
l0 as (select node_id, node_id as label from {{ ref('int_identity_nodes') }}),
{% for i in range(1, passes + 1) %}
l{{ i }} as (
    select n.node_id,
           least(n.label, coalesce(min(m.label), n.label)) as label
    from l{{ i - 1 }} n
    left join recursive_free_edges e on e.src = n.node_id
    left join l{{ i - 1 }} m on m.node_id = e.dst
    group by n.node_id, n.label
){{ "," if not loop.last }}
{% endfor %}
select
    l.node_id,
    nd.node_type,
    l.label,
    p.label as previous_pass_label,
    {{ customer_key('l.label') }} as customer_key
from l{{ passes }} l
join l{{ passes - 1 }} p using (node_id)
join {{ ref('int_identity_nodes') }} nd using (node_id)
