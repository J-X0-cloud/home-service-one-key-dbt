{{ config(severity = 'warn') }}
-- Calls tagged Booked with no Jobber job once the window has passed. Warns (lists the calls), does not stop the build.
select call_id, lead_id, lead_month from {{ ref('qa_booked_tag_without_job') }}
