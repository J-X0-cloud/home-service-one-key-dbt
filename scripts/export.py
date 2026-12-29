"""Export the dbt run's tables and artifacts to JSON for the page. Usage: export.py <label> <out_dir>"""
import duckdb, json, sys, os
label, out = sys.argv[1], sys.argv[2]
here = os.path.join(os.path.dirname(__file__), '..')
os.makedirs(out, exist_ok=True)
con = duckdb.connect(os.path.join(here, 'one_key.duckdb'), read_only=True)
def rows(sql):
    cur = con.execute(sql); cols = [d[0] for d in cur.description]
    return [{c: (float(v) if hasattr(v, 'as_integer_ratio') and not isinstance(v, (int, float)) else v) for c, v in zip(cols, r)} for r in cur.fetchall()]
rr = json.load(open(os.path.join(here, 'target', 'run_results.json')))
man = json.load(open(os.path.join(here, 'target', 'manifest.json')))
statuses = {}
for r in rr['results']:
    kind = r['unique_id'].split('.')[0]
    statuses.setdefault(kind, {}).setdefault(r['status'], 0); statuses[kind][r['status']] += 1
tests = [{"name": r['unique_id'].split('.')[2], "status": r['status'], "failures": r.get('failures'),
          "time_s": round(r['execution_time'], 3)} for r in rr['results'] if r['unique_id'].startswith('test.')]
res = {
    "label": label,
    "booked_windows": None,
    "default_window_days": None,
    "run": {"generated_at": rr['metadata']['generated_at'], "dbt_version": rr['metadata']['dbt_version'],
            "adapter": man['metadata'].get('adapter_type'), "elapsed_s": round(rr['elapsed_time'], 2),
            "invocation_id": rr['metadata']['invocation_id'], "statuses": statuses,
            "models": sum(1 for k in man['nodes'] if k.startswith('model.')),
            "tests": sum(1 for k in man['nodes'] if k.startswith('test.')),
            "seeds": sum(1 for k in man['nodes'] if k.startswith('seed.'))},
    "tests": tests,
    "booking_rate": rows("select * from mart_booking_rate order by method, period"),
    "tie_out": rows("select * from mart_tie_out")[0],
    "booked_by_job_type": rows("select * from mart_booked_by_job_type order by method, job_type"),
    "booked_tag_without_job": rows("""select q.call_id, q.lead_month, q.n_calls, k.caller_id_name, k.phone_e164, k.start_time_local
        from qa_booked_tag_without_job q join stg_callrail__calls k using (call_id) order by k.start_time_local"""),
}
for k in ('booked_windows', 'default_window_days'):
    res[k] = res['booking_rate'][0][k]
json.dump(res, open(os.path.join(out, f'run_{label}.json'), 'w'), indent=1, default=str)
if len(sys.argv) > 3 and sys.argv[3] == 'full':
    full = {
        "review_queue": rows("select * from review_queue order by rule, a_id, b_id"),
        "kept_separate": rows("select * from kept_separate order by a_id"),
        "proposed_changes": rows("select * from proposed_changes order by into_client_id, from_client_id"),
        "audit_log": rows("select * from audit_log order by change_id"),
        "customers": rows("select count(*) as customers, sum(case when n_jobber_clients > 1 then 1 else 0 end) as with_2plus_clients from dim_customer")[0],
        "auto_edges": rows("select rule, count(*) as n from int_identity_edges group by rule order by rule"),
        "sample_calls": rows("select call_id, phone_raw, phone_e164 from stg_callrail__calls where phone_raw not like '+1%' order by call_id"),
        "sample_jobber_phones": rows("select client_id, phone_raw, phone_e164 from stg_jobber__client_phones where phone_raw like '%ext%' or phone_raw like '+1 %' order by client_id limit 8"),
    }
    json.dump(full, open(os.path.join(out, 'queue.json'), 'w'), indent=1, default=str)
print('exported', label, res['run']['statuses'])
