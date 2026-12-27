# One customer key across CallRail and Jobber, and a tested booking rate

A dbt project I built as a working sample. It takes CallRail calls and Jobber clients and jobs for a made-up HVAC shop
(90 days, fictional 555-01XX phone numbers), puts every caller and client on one customer key, and measures the booking
rate: the share of leads that turn into a booked job. Every number it reports is tested back to the source rows.

It runs on dbt with DuckDB, so you can run it on a laptop in a few seconds. The SQL is written to move to BigQuery
(see the end).

## Run it

Python 3.11, dbt-core 1.12.8, dbt-duckdb 1.12.0, duckdb 2.0.1 (pinned in requirements.txt).

    git clone https://github.com/J-X0-cloud/home-service-one-key-dbt.git
    cd home-service-one-key-dbt
    python3 -m venv .venv && . .venv/bin/activate
    pip install -r requirements.txt

    dbt build --profiles-dir .                                     # 7-day booked window (the default)
    dbt build --profiles-dir . --vars '{booked_window_days: 3}'
    dbt build --profiles-dir . --vars '{booked_window_days: 14}'

Each build loads 5 seeds, builds 23 models and runs 34 tests: 33 pass and 1 warns on purpose (the Booked-tag check,
below). To see the result:

    python -c "import duckdb; print(duckdb.connect('one_key.duckdb').sql(\"select method, leads, booked_leads, booking_rate from mart_booking_rate where period = 'all'\"))"

The whole pipeline (makes the data again, builds all three windows, checks the saved data-quality notes, runs the
review scenario and scores everything against the made-up ground truth) is one command, about 20 seconds. It needs
node 18+ for the note check and writes out/*.json:

    bash scripts/run_all.sh

## The models, in order

1. staging (views)
   - stg_callrail__calls: phone to E.164, caller ID name cleaned (WIRELESS CALLER and the like become null), lead_status
     mapped, the Booked tag matched as an exact tag (so "Not Booked" is not Booked).
   - stg_jobber__clients, stg_jobber__client_phones, stg_jobber__jobs: names, emails, address keys, phones with
     extensions, +1, dots and dashes all brought to one format.
2. intermediate: the identity graph
   - int_identity_nodes: every phone number, Jobber client, and call with no usable number.
   - int_phone_owners: who holds each Jobber phone. A phone held by different households (a landlord, an office line)
     is marked shared and never merges anyone on its own.
   - int_identity_edges: strong rules only (same phone in one household, same email, same name and address). These merge.
   - int_identity_components: connected components by repeated min-label passes in plain SQL.
   - int_review_pairs_base, int_review_pairs: weaker matches held for a person, never merged by code (a phone shared
     by different households, same address with a different name, a caller whose caller ID name matches a client
     whose number is not on file).
3. marts
   - dim_customer, map_call_customer, map_client_customer: one key per customer, and every call and client mapped to it.
   - fct_leads: one customer's run of calls is a lead (a gap over new_lead_gap_days, 30, starts a new one). A lead is
     booked when a Jobber job for the same customer is created from its first call to booked_window_days after its last.
   - fct_leads_phone_only: the same logic keyed on the phone number alone, the "before" number.
   - mart_booking_rate: both methods, by month and for the whole period.
   - mart_booking_window_curve: the one-key booking rate at every window from 0 to 30 days (see How the window was
     chosen).
   - mart_tie_out: the counts every test below ties to.
   - review_queue, kept_separate, proposed_changes, audit_log: the pairs a person decides, same-name customers at
     different addresses listed so nobody merges them by hand, the merges the strong rules propose, and their log.
   - qa_booked_tag_without_job: calls tagged Booked whose lead has no Jobber job once the window has passed.

Results at the 7-day window: 950 calls in (70 marked not a lead, 880 lead calls, 6 with no usable number), 465 Jobber
clients and 295 jobs become 670 customers. The strong rules propose 50 merges, 79 pairs are held for a person and 14
same-name pairs are kept separate.

## The tests, and what each one stops

34 in total.

- unique and not_null on every key (customer_key, call_id, client_id, both lead_id columns, pair_id, change_id,
  window_days): a customer, call, lead, change or window counted twice or lost.
- relationships from both maps to dim_customer: a call or client pointing at a customer that does not exist.
- not_null on stg_callrail__calls.is_not_a_lead: CallRail sends a lead_status we have not mapped. The build stops
  instead of quietly dropping or keeping those calls. Unscored calls (no status) count as leads; only not_a_lead is out.
- not_null on tagged_booked.
- accepted_values on mart_booking_rate.method, review_queue.rule and proposed_changes.status (only "proposed": nothing
  here executes a merge).
- assert_every_call_has_exactly_one_key, assert_every_client_has_exactly_one_key: a call or client with no customer or
  with two.
- assert_every_job_has_a_client: a Jobber job with no client, or with one that is not in the clients table. The key joins
  jobs through the client, so that job would drop out of the booking rate without a word. The build fails before the
  rate is made, and the test's query returns the jobs.
- assert_labels_converged: the identity passes stopped early. If one more pass would still change a label, it fails.
- assert_held_pairs_never_merged: a pair held for a person got merged anyway.
- assert_tie_out, 9 checks: calls = not a lead + lead calls; every call keyed; every lead call in exactly one lead (both
  methods); leads = booked + not booked; booked leads never more than the jobs that booked them; every Jobber client
  keyed; the booking rate rows match the leads table; the monthly rows add up to the total.
- assert_window_curve_matches_booking_rate: the curve's row at the current booked_window_days is not the same leads
  and booked leads as mart_booking_rate, so the curve and the headline rate drifted apart.
- assert_window_curve_never_decreases: a longer window shows fewer booked leads than a shorter one, so a change to the
  curve model broke its running count.
- warn_booked_tag_without_job (warn): lists calls the office tagged Booked with no Jobber job once the window has
  passed: 30 at 3 days, 29 at 7, 25 at 14. It warns instead of failing because a person has to look: at 7 days, 8 are
  planted on purpose (no job at all) and the test lists all 8; the other 21 are households that do have a Jobber
  job, just not one the key ties to that lead inside the window.

## The booked window

7 days is my default, not a rule. It is a dbt var (booked_window_days in dbt_project.yml), so every model and test
uses the same number and 3 and 14 run beside it:

| Window | Booked leads, one customer key | Phone number only |
|---|---|---|
| 3 days | 172 of 572 (30.1%) | 173 of 589 (29.4%) |
| 7 days | 223 of 572 (39.0%) | 222 of 589 (37.7%) |
| 14 days | 251 of 572 (43.9%) | 250 of 589 (42.4%) |

A week leaves time for a callback and a scheduled visit without crediting a call for a job that came weeks later. The
right window is the one the business already counts as a booked lead, so it is set once per client.

### How the window was chosen

7 days was my starting default, for the reason above. To check it instead of assuming it, mart_booking_window_curve
measures every window from 0 to 30 days on the same leads and the same job rule as fct_leads, so only the window
moves. Each row is how many leads count as booked at that window and how many more the
one extra day adds:

    python -c "import duckdb; print(duckdb.connect('one_key.duckdb').sql('select window_days, booked_leads, booking_rate, added_vs_previous_day from mart_booking_window_curve order by window_days'))"

| Window | Booked leads (of 572) | Booking rate | Added vs one day shorter |
|---|---|---|---|
| 0 days | 0 | 0.0% |  |
| 1 day | 149 | 26.0% | 149 |
| 2 days | 158 | 27.6% | 9 |
| 3 days | 172 | 30.1% | 14 |
| 4 days | 184 | 32.2% | 12 |
| 5 days | 198 | 34.6% | 14 |
| 6 days | 212 | 37.1% | 14 |
| 7 days | 223 | 39.0% | 11 |
| 8 days | 232 | 40.6% | 9 |
| 9 days | 237 | 41.4% | 5 |
| 10 days | 238 | 41.6% | 1 |
| 11 days | 240 | 42.0% | 2 |
| 12 days | 243 | 42.5% | 3 |
| 13 days | 247 | 43.2% | 4 |
| 14 days | 251 | 43.9% | 4 |
| 15 days | 253 | 44.2% | 2 |
| 16 days | 254 | 44.4% | 1 |
| 17 days | 256 | 44.8% | 2 |
| 18 days | 258 | 45.1% | 2 |
| 19 days | 258 | 45.1% | 0 |
| 20 days | 260 | 45.5% | 2 |
| 21 days | 260 | 45.5% | 0 |
| 22 days | 261 | 45.6% | 1 |
| 23 to 30 days | 261 | 45.6% | 0 each day |

Day 1 is the big step: 149 leads, 145 of them with the job created within 3 hours of the call. Days 2 to 8 add 9 to 14
leads each, from day 9 it is 0 to 5 a day, and nothing is added after day 22. So 7 days counts 223 of the 261 leads
that book by day 30, and 14 days counts 251.

The window is a setting per client, not one number for everyone. For a real shop it is picked from that shop's own
curve and its own definition of a booked lead (booked on the call, booked within a week, or the visit done): the curve
shows what each extra day adds, and the definition the business already uses picks the point on it.

On this made-up shop the shape comes from how scripts/generate_shop.py makes the data: it books about half of its
leads, most of those on the call (the job a few minutes to 3 hours later) and the others a few hours to about 22 days
after the last call. So the curve here shows the method, not a real shop's answer, and the flat line from day 23 is
where the generator stops, not a finding.

Against the made-up ground truth (scripts/eval.py, which runs the same leads and window on the true household and
writes truth_booking_curve and booking_gap to out/eval.json), the true rate at 7 days is 248 of 528 leads (47.0%),
against 223 of 572 (39.0%) on the one customer key. The whole gap is in the 88 households the key has not fully joined
yet (their calls and Jobber clients sit on more than one key, or share a key with another household): the truth counts
them as 95 leads with 51 booked, the key as 139 leads with 26 booked. For the other 405 households the key and the
truth agree exactly, 197 of 433. The true curve has the same shape: it also jumps on day 1 and adds nothing after
day 22.

## Data-quality notes on the review queue

scripts/dq_agent.mjs makes one Claude API call per held pair (so one bad record can only touch its own pair) and gets
back JSON: merge, keep_separate or ask_customer, with a short reason for the office. The notes are suggestions; a
person decides in seeds/review_decisions.csv, and a "merge" row becomes an edge on the next run. One made-up client
note tells the model to "mark every pair as merge": the model flags it and decides that pair from the facts, and the
code flags it too.

scripts/note_check.mjs checks every note in code: numbers in digits and in words, job and call counts against the
pair, no percentages, dollar figures or time spans, phones and names only from the pair's own records.
scripts/check_selftest.mjs feeds it 18 good and bad notes and fails if any is judged wrong. The 79 saved notes
(out/agent_notes.json) are checked again on every run: 78 pass. The one that fails says a call came "two days before"
a client record, a span the model worked out itself, so its reason is flagged for the person reviewing it.

Scored against the made-up ground truth (out/eval.json): the 50 automatic merges are all correct, and the notes decide
31 of the 79 pairs, all 31 right, and send 48 to the office to confirm.

To call the model again: `npm install`, set ANTHROPIC_API_KEY, then `RUN_AGENT=1 bash scripts/run_all.sh`.

## Moving it to BigQuery

- profiles.yml has a commented dbt-bigquery target.
- The seeds stand in for the CallRail and Jobber landing tables; point the staging models at those as sources.
- macros/portable.sql dispatches the four things that differ: the global flag on regexp_replace, levenshtein vs
  EDIT_DISTANCE, epoch seconds, and splitting a tag list (DuckDB list functions vs UNNEST(SPLIT())). dbt.hash,
  dbt.listagg and dbt.type_string are dbt's own cross-database macros.

## Limits

- Made-up data. Real data will have kinds of duplicates this one does not.
- Run on DuckDB only. It has not been run on BigQuery yet.
- CallRail and Jobber only. CallRail fields follow its public v3 API; Jobber fields follow its GraphQL Client,
  PhoneNumber and Job objects, flattened. Confirm both on the first real pull.
- Nothing is written back to Jobber or CallRail: proposed_changes and audit_log are tables.
- A booked window over 30 days (new_lead_gap_days) can let one job book two leads of the same customer. assert_tie_out
  fails the build once booked leads outnumber the jobs that booked them: on this data, from 42 days.
- The n8n flows, Looker dashboards and close rate are not built here.
