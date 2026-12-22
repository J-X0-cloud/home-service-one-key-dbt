-- Fails if one more min-label pass would still change a node: raise var label_passes.
select node_id, label, previous_pass_label from {{ ref('int_identity_components') }}
where label <> previous_pass_label
