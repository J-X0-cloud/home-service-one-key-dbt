#!/usr/bin/env bash
# One command: data -> dbt (default window 3, 14, 7 days; repair and install keep their own) -> agent notes (reused unless RUN_AGENT=1) -> note check -> scenario -> eval -> page.
# Needs: python3 with dbt-duckdb (pip install -r requirements.txt) and node 18+ (only for the agent and the note check).
set -euo pipefail
cd "$(dirname "$0")/.."
DBT=${DBT:-dbt}; PY=${PY:-python3}; OUT=out
mkdir -p "$OUT"
empty_decisions() { printf 'pair_id,decision,decided_by,decided_at\n' > seeds/review_decisions.csv; }
$PY scripts/generate_shop.py
empty_decisions
for w in 3 14 7; do
  $DBT build --profiles-dir . --vars "{booked_window_days: $w}" > "$OUT/dbt_build_w$w.log"
  if [ "$w" = 7 ]; then $PY scripts/export.py "w$w" "$OUT" full; else $PY scripts/export.py "w$w" "$OUT"; fi
done
cp target/run_results.json "$OUT/run_results_w7.json"
if [ "${RUN_AGENT:-0}" = 1 ] || [ ! -f "$OUT/agent_notes.json" ]; then
  echo "running the data-quality agent (needs ANTHROPIC_API_KEY)"; node scripts/dq_agent.mjs "$OUT/queue.json" "$OUT/agent_notes.json"
else
  echo "reusing $OUT/agent_notes.json (RUN_AGENT=1 to call the model again)"
fi
if command -v node >/dev/null; then
  node scripts/recheck_notes.mjs "$OUT/queue.json" "$OUT/agent_notes.json"
  node scripts/check_selftest.mjs "$OUT/queue.json" "$OUT/check_selftest.json"
else
  echo "node not found: skipping the note check and its self-test"
fi
# scenario: the office approves the agent's merge suggestions, then the same models run again
$PY scripts/decisions_from_agent.py "$OUT/agent_notes.json" seeds/review_decisions.csv
$DBT build --profiles-dir . > "$OUT/dbt_build_scenario.log"
$PY scripts/export.py scenario "$OUT"
# back to the plain 7-day run, then score against the ground truth
empty_decisions
$DBT build --profiles-dir . > "$OUT/dbt_build_final.log"
$PY scripts/eval.py "$OUT/agent_notes.json" "$OUT/eval.json" > /dev/null
$PY scripts/build_page.py
$PY scripts/check_page.py
echo "done: $OUT/run_w7.json, run_w3.json, run_w14.json, run_scenario.json, queue.json, eval.json"
