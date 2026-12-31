"""Score the run against the made-up shop's ground truth (only possible because the data is synthetic).
Usage: eval.py <agent_notes.json> <out.json>. Reads one_key.duckdb (the 7-day baseline run)."""
import duckdb, json, csv, os, sys, itertools, collections, datetime as dt
here = os.path.join(os.path.dirname(__file__), '..')
gt = os.path.join(here, 'ground_truth')
con = duckdb.connect(os.path.join(here, 'one_key.duckdb'), read_only=True)
q = lambda s: con.execute(s).fetchall()
client_hh = {r['client_id']: r['household_id'] for r in csv.DictReader(open(os.path.join(gt, 'truth_clients.csv')))}
call_hh = {r['call_id']: r['household_id'] for r in csv.DictReader(open(os.path.join(gt, 'truth_calls.csv')))}
seeded = json.load(open(os.path.join(gt, 'seeded.json')))
client_key = dict(q("select client_id, customer_key from map_client_customer"))
# 1. matcher, over every pair of Jobber clients
by_key = collections.defaultdict(list)
for c, k in client_key.items(): by_key[k].append(c)
auto_pairs = {tuple(sorted(p)) for cs in by_key.values() for p in itertools.combinations(cs, 2)}
by_hh = collections.defaultdict(list)
for c, h in client_hh.items(): by_hh[h].append(c)
true_pairs = {tuple(sorted(p)) for cs in by_hh.values() for p in itertools.combinations(cs, 2)}
held = {tuple(sorted((a[2:], b[2:]))) for a, b in q("select node_a, node_b from int_review_pairs where node_a like 'c:%' and node_b like 'c:%'")}
tp = len(auto_pairs & true_pairs)
matcher = {
    "client_pairs_auto_merged": len(auto_pairs), "auto_merged_correct": tp, "auto_merge_precision": round(tp / len(auto_pairs), 4) if auto_pairs else None,
    "true_duplicate_client_pairs": len(true_pairs), "auto_merge_recall": round(tp / len(true_pairs), 4) if true_pairs else None,
    "true_pairs_not_merged": len(true_pairs - auto_pairs), "of_those_held_for_review": len((true_pairs - auto_pairs) & held),
    "client_pairs_held": len(held), "held_pairs_truly_same": len(held & true_pairs),
}
# calls linked to a Jobber client: is it that client's household?
rows = q("""select m.call_id, mc.client_id from map_call_customer m join map_client_customer mc using (customer_key) where not m.is_not_a_lead""")
link = collections.defaultdict(set)
for call, cl in rows: link[call].add(client_hh[cl])
linked_ok = sum(1 for call, hhs in link.items() if call_hh[call] in hhs and len(hhs) == 1)
matcher.update({"lead_calls_linked_to_a_jobber_client": len(link), "linked_to_the_right_household": linked_ok,
                "call_link_precision": round(linked_ok / len(link), 4) if link else None})
# 2. true booking rate: same lead and window rules, keyed on the true household. Repairs and installs keep their own
# window from the run; window_days below is the default window, for every other job.
job_type = dict(q("select job_id, job_type from stg_jobber__jobs"))
own_window = dict(q("select distinct job_type, window_days from mart_booked_by_job_type where job_type <> 'other'"))
def epoch(s): return dt.datetime.fromisoformat(s).timestamp()
calls = [r for r in csv.DictReader(open(os.path.join(here, 'seeds', 'raw_callrail__calls.csv'))) if r['lead_status'] != 'not_a_lead']
jobs = list(csv.DictReader(open(os.path.join(here, 'seeds', 'raw_jobber__jobs.csv'))))
def truth_rate(window_days, gap_days=30, households=None):
    per = collections.defaultdict(list)
    for c in calls: per[call_hh[c['id']]].append(epoch(c['start_time']))
    hh_jobs = collections.defaultdict(list)
    for j in jobs: hh_jobs[client_hh[j['client_id']]].append((epoch(j['createdAt']), own_window.get(job_type[j['id']], window_days)))
    leads = booked = 0
    for hh, ts in per.items():
        if households is not None and hh not in households: continue
        ts.sort(); eps = [[ts[0], ts[0]]]
        for t in ts[1:]:
            if t - eps[-1][1] > gap_days * 86400: eps.append([t, t])
            else: eps[-1][1] = t
        for a, b in eps:
            leads += 1
            if any(a <= j <= b + days * 86400 for j, days in hh_jobs.get(hh, [])): booked += 1
    return {"leads": leads, "booked_leads": booked, "booking_rate": round(booked / leads, 4)}
truth = {str(w): truth_rate(w) for w in (3, 7, 14)}
# the same truth at every default window of mart_booking_window_curve, beside the one-key curve
truth_curve = [{"window_days": w, "one_key": {"leads": l, "booked_leads": b}, "truth": truth_rate(w)}
               for w, l, b in q("select window_days, leads, booked_leads from mart_booking_window_curve order by window_days")]
# where the gap sits at this run's windows: households whose calls and Jobber clients sit on one key of their own,
# and the rest (on more than one key, or on a key shared with another household)
window = q("select max(default_window_days) from mart_booking_rate")[0][0]
hh_keys, key_hhs = collections.defaultdict(set), collections.defaultdict(set)
for call, k in q("select call_id, customer_key from map_call_customer where not is_not_a_lead"): hh_keys[call_hh[call]].add(k)
for cl, k in client_key.items(): hh_keys[client_hh[cl]].add(k)
for h, ks in hh_keys.items():
    for k in ks: key_hhs[k].add(h)
callers = {call_hh[c['id']] for c in calls}
apart = {h for h in callers if len(hh_keys[h]) > 1 or any(len(key_hhs[k]) > 1 for k in hh_keys[h])}
apart_keys = {k for h in apart for k in hh_keys[h]}
key_leads = q("select lead_key, is_booked from fct_leads")
def key_rate(on_apart):
    booked = [b for k, b in key_leads if (k in apart_keys) == on_apart]
    return {"leads": len(booked), "booked_leads": sum(booked), "booking_rate": round(sum(booked) / len(booked), 4) if booked else None}
gap = {"default_window_days": window, "own_windows": own_window, "households_with_lead_calls": len(callers),
       "joined": {"households": len(callers - apart), "truth": truth_rate(window, households=callers - apart), "one_key": key_rate(False)},
       "not_fully_joined": {"households": len(apart), "truth": truth_rate(window, households=apart), "one_key": key_rate(True)}}
# 3. the Booked-tag test
flagged = [r[0] for r in q("select call_id from qa_booked_tag_without_job")]
jobs_hh = {client_hh[j['client_id']] for j in jobs}
booked_tag = {"flagged": len(flagged), "seeded_missing_jobs": len(seeded['booked_tag_without_job']),
              "seeded_caught": sum(1 for c in seeded['booked_tag_without_job'] if c in flagged),
              "flagged_where_household_has_a_job_under_another_record": sum(1 for c in flagged if c not in seeded['booked_tag_without_job'] and call_hh[c] in jobs_hh)}
# 4. the agent, against the truth for each held pair
def node_hh(kind, rid):
    if kind == 'Jobber client': return {client_hh[rid]}
    return {call_hh[c] for (c,) in q(f"select call_id from stg_callrail__calls where phone_e164 = '{rid}'")}
notes = json.load(open(sys.argv[1]))
queue = {r[0]: r[1:] for r in q("select pair_id, a_kind, a_id, b_kind, b_id from review_queue")}
agree = collections.Counter(); detail = []
for n in notes['notes']:
    if 'error' in n: continue
    ak, ai, bk, bi = queue[n['pair_id']]
    ha, hb = node_hh(ak, ai), node_hh(bk, bi)
    same = len(ha) == 1 and ha == hb
    want = 'merge' if same else 'keep_separate'
    if n['action'] == 'ask_customer': agree['ask_customer_' + ('same' if same else 'different')] += 1
    elif n['action'] == want: agree['right'] += 1
    else: agree['wrong'] += 1
    detail.append({"pair_id": n['pair_id'], "truth": want, "agent": n['action']})
decided = agree['right'] + agree['wrong']
agent = {"pairs": len(detail), "decided": decided, "right": agree['right'], "wrong": agree['wrong'],
         "decided_accuracy": round(agree['right'] / decided, 4) if decided else None,
         "asked_office": agree['ask_customer_same'] + agree['ask_customer_different'],
         "asked_and_truly_same": agree['ask_customer_same'], "asked_and_truly_different": agree['ask_customer_different'],
         "per_pair": detail}
out = {"matcher": matcher, "truth_booking_rate": truth, "truth_booking_curve": truth_curve, "booking_gap": gap,
       "booked_tag_test": booked_tag, "agent": agent,
       "seeded": {"duplicate_kinds": collections.Counter(seeded['dupe_kinds'].values()), "same_name_different_address": len(seeded['same_name_different_address']),
                  "shared_landlines": len(seeded['shared_landlines']), "injection_client": seeded['injection_client'], "edge_cases": seeded['edge_cases']}}
json.dump(out, open(sys.argv[2], 'w'), indent=1)
print(json.dumps({k: v for k, v in out.items() if k != 'agent'}, indent=0)[:1500]); print({k: v for k, v in agent.items() if k != 'per_pair'})
