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

    dbt build --profiles-dir .                                     # repair 2 days, install 14, anything else 7
    dbt build --profiles-dir . --vars '{booked_window_days: 3}'
    dbt build --profiles-dir . --vars '{booked_window_days: 14}'

The last two move only the default window; repairs and installs keep their own.

Each build loads 5 seeds, builds 24 models and runs 43 tests (39 data tests, 4 unit tests): 42 pass and 1 warns on
purpose (the Booked-tag check, below). To see the result:

    python -c "import duckdb; print(duckdb.connect('one_key.duckdb').sql(\"select method, leads, booked_leads, booking_rate from mart_booking_rate where period = 'all'\"))"

The whole pipeline (makes the data again, builds with the default at 3, 7 and 14 days, checks the saved data-quality notes, runs the
review scenario and scores everything against the made-up ground truth) is one command, under a minute. It needs
node 18+ for the note check and writes out/*.json:

    bash scripts/run_all.sh

## The page for the shop owner

    python scripts/build_page.py      # writes site/index.html from the tables dbt just built
    python scripts/check_page.py      # reads every number back out of the page and compares it with its table

One plain HTML file with the booking rate, the months, what was booked by job type, a slider for the default window,
the calls marked Booked with no job, and how many possible duplicates wait for a person. There is no server and nothing
is loaded from elsewhere. It is a report, not an app: no login, and nothing on it writes back to Jobber or CallRail.

## The models, in order

1. staging (views)
   - stg_callrail__calls: phone to E.164, caller ID name cleaned (WIRELESS CALLER and the like become null), lead_status
     mapped, the Booked tag matched as an exact tag (so "Not Booked" is not Booked).
   - stg_jobber__jobs: the job's type (repair, install or other) from its title.
   - stg_jobber__clients, stg_jobber__client_phones: names, emails, address keys, phones with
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
     booked when a Jobber job for the same customer is created from its first call to that job's own window after its
     last: 2 days for a repair, 14 for an install, booked_window_days (7) for anything else. It keeps the job that
     booked it, that job's type and the window it had.
   - fct_leads_phone_only: the same logic keyed on the phone number alone, the "before" number.
   - mart_booking_rate: both methods, by month and for the whole period, with the windows it used.
   - mart_booked_by_job_type: the booked leads split by the type of the job that booked them.
   - mart_booking_window_curve: the one-key booking rate at every default window from 0 to 30 days (see The booked
     window).
   - mart_tie_out: the counts every test below ties to.
   - review_queue, kept_separate, proposed_changes, audit_log: the pairs a person decides, same-name customers at
     different addresses listed so nobody merges them by hand, the merges the strong rules propose, and their log.
   - qa_booked_tag_without_job: calls tagged Booked whose lead has no Jobber job once the longest window has passed.

Results: 950 calls in (70 marked not a lead, 880 lead calls, 6 with no usable number), 465 Jobber
clients and 295 jobs become 670 customers. The strong rules propose 50 merges, 79 pairs are held for a person and 14
same-name pairs are kept separate.

## The tests, and what each one stops

43 in total: 39 data tests and 4 unit tests.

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
- assert_labels_converged: the identity passes stopped early. If one more pass would still change a label, it fails.
- assert_held_pairs_never_merged: a pair held for a person got merged anyway.
- assert_tie_out, 9 checks: calls = not a lead + lead calls; every call keyed; every lead call in exactly one lead (both
  methods); leads = booked + not booked; booked leads never more than the jobs that booked them; every Jobber client
  keyed; the booking rate rows match the leads table; the monthly rows add up to the total.
- assert_window_curve_matches_booking_rate: the curve's row at the current booked_window_days is not the same leads
  and booked leads as mart_booking_rate, so the curve and the headline rate drifted apart.
- assert_window_curve_never_decreases: a longer window shows fewer booked leads than a shorter one, so a change to the
  curve model broke its running count.
- accepted_values and not_null on the job types: a type the windows do not know.
- booked_window_by_job_type, and the same for the phone-only method (unit tests): a wrong window. A repair exactly 2
  days after the last call books and one second later does not; the same for an install at 14 days and any other job at
  the default; a late repair does not hide an install that came in time; days count from the last call, not the first.
  They read the repair and install windows from dbt_project.yml.
- default_window_follows_its_setting (unit test): moving booked_window_days moved a repair or an install, or did not
  move the rest.
- job_type_from_title (unit test): a title landed on the wrong type.
- assert_booked_leads_follow_the_client_windows: checks every job and every lead again from the raw job titles, for
  the customer key and for the phone number alone, with 2 and 14 written out in the test. A job whose title or
  setting gives it the wrong window fails even when no lead's result depends on it.
- assert_booked_by_job_type_adds_up: the split by job type does not add up to the booking rate, or shows a window its
  leads were not booked with.
- warn_booked_tag_without_job (warn): lists calls the office tagged Booked with no Jobber job. With no job there is no
  job type yet, so it waits out the longest window (14 days) before it calls one missing. It lists 25, and warns
  instead of failing because a person has to look: 8 are planted on purpose (no job at all) and it lists all 8; the
  other 17 are households that do have a Jobber job, just not one the key ties to that lead inside its window.

## The booked window

The window depends on the job's type, set in dbt_project.yml:

    booked_window_days_by_job_type:
      repair: 2
      install: 14
    booked_window_days: 7          # every other job
    job_type_title_words:
      repair: ["repair"]
      install: ["install"]

| Job type | Window | Jobber jobs | Leads it booked, one customer key | Phone number only |
|---|---|---|---|---|
| repair | 2 days | 67 | 33 | 34 |
| install | 14 days | 39 | 34 | 31 |
| other | 7 days | 189 | 142 | 143 |
| all | | 295 | 209 of 572 (36.5%) | 208 of 589 (35.3%) |

With one 7-day window for every job it was 223 of 572 (39.0%) on the customer key and 222 of 589 (37.7%) by phone.

- A day is 24 hours from the lead's last call, so a repair books up to 48 hours after it.
- Every job is checked against its own window. A lead with a repair that came too late and an install that came in time
  is booked, by the install.
- The type comes from the job title, because that is what this data has. Repair is Furnace repair and Heat pump repair;
  install is Thermostat install. Furnace replacement estimate and Water heater replacement say neither word, so they
  stay on the default. If the shop counts a replacement as an install, add "replacement" to the install words and to
  the two tests that write the rule out, job_type_from_title and assert_booked_leads_follow_the_client_windows. They
  fail until they agree.
- A title that fits no type, or both, is "other". If a real account has a job type field, stg_jobber__jobs is the one
  place to read it.
- A wrong window in the settings stops the build. Tried on purpose: repair at 1 or 3 days, install at 13 or 15, the
  two swapped, the types ignored, and a tune-up, a duct cleaning or a maintenance visit counted as a repair or as an
  install. Each one fails. A window that is not a whole number stops it too. The default is not pinned to 7, because
  it is meant to be moved (next section); the tests check that every other job really uses it.

### The default for everything else

7 days is my default, not a rule, and it can be moved from the command line:

| Default window | Booked leads, one customer key | Phone number only |
|---|---|---|
| 3 days | 179 of 572 (31.3%) | 178 of 589 (30.2%) |
| 7 days | 209 of 572 (36.5%) | 208 of 589 (35.3%) |
| 14 days | 227 of 572 (39.7%) | 227 of 589 (38.5%) |

A week leaves time for a callback and a scheduled visit without crediting a call for a job that came weeks later. To
check it instead of assuming it, mart_booking_window_curve measures every default from 0 to 30 days on the same leads
and the same job rule as fct_leads. Repairs and installs keep their own windows on every row, so only the rest moves:

    python -c "import duckdb; print(duckdb.connect('one_key.duckdb').sql('select window_days, booked_leads, booking_rate, added_vs_previous_day from mart_booking_window_curve order by window_days'))"

| Default window | Booked leads (of 572) | Booking rate | Added vs one day shorter |
|---|---|---|---|
| 0 days | 67 | 11.7% |  |
| 1 day | 167 | 29.2% | 100 |
| 2 days | 172 | 30.1% | 5 |
| 3 days | 179 | 31.3% | 7 |
| 4 days | 186 | 32.5% | 7 |
| 5 days | 196 | 34.3% | 10 |
| 6 days | 203 | 35.5% | 7 |
| 7 days | 209 | 36.5% | 6 |
| 8 days | 216 | 37.8% | 7 |
| 9 days | 219 | 38.3% | 3 |
| 10 days | 220 | 38.5% | 1 |
| 11 days | 222 | 38.8% | 2 |
| 12 days | 223 | 39.0% | 1 |
| 13 days | 226 | 39.5% | 3 |
| 14 days | 227 | 39.7% | 1 |
| 15 to 16 days | 227 | 39.7% | 0 each day |
| 17 days | 229 | 40.0% | 2 |
| 18 days | 230 | 40.2% | 1 |
| 19 days | 230 | 40.2% | 0 |
| 20 days | 232 | 40.6% | 2 |
| 21 days | 232 | 40.6% | 0 |
| 22 days | 233 | 40.7% | 1 |
| 23 to 30 days | 233 | 40.7% | 0 each day |

The 67 at 0 days are the leads a repair or an install books inside its own window. Day 1 is the big step, days 2 to 8
add 5 to 10 leads each, from day 9 it is 0 to 3 a day, and nothing is added after day 22.

For a real shop the default is picked from that shop's own curve and its own definition of a booked lead (booked on the
call, booked within a week, or the visit done): the curve shows what each extra day adds, and the definition the
business already uses picks the point on it.

On this made-up shop the shape comes from how scripts/generate_shop.py makes the data: it books about half of its
leads, most of those on the call (the job a few minutes to 3 hours later) and the others a few hours to about 22 days
after the last call. It does not time a repair differently from an install. So the curve and the split by type show the
method, not a real shop's answer.

Against the made-up ground truth (scripts/eval.py, which runs the same leads and windows on the true household and
writes truth_booking_curve and booking_gap to out/eval.json), the true rate is 232 of 528 leads (43.9%), against 209 of
572 (36.5%) on the one customer key. The whole gap is in the 88 households the key has not fully joined yet (their calls
and Jobber clients sit on more than one key, or share a key with another household): the truth counts them as 95 leads
with 50 booked, the key as 139 leads with 27 booked. For the other 405 households the key and the truth agree exactly,
182 of 433.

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
- A default window over 30 days (new_lead_gap_days) can let one job book two leads of the same customer. assert_tie_out
  fails the build once booked leads outnumber the jobs that booked them: on this data, from 42 days.
- The n8n flows, Looker dashboards and close rate are not built here.
