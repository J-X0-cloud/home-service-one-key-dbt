"""Scenario only: treat every pair the agent marked "merge" as approved by the office, to show what the queue is worth.
In a real setup this file is written by the review step (a person's decision), never by the agent."""
import json, sys, csv
notes = json.load(open(sys.argv[1]))['notes']
with open(sys.argv[2], 'w', newline='') as f:
    w = csv.writer(f); w.writerow(['pair_id', 'decision', 'decided_by', 'decided_at'])
    for n in notes:
        if n.get('action') == 'merge': w.writerow([n['pair_id'], 'merge', 'scenario: agent suggestion treated as approved', ''])
print('scenario decisions:', sum(1 for n in notes if n.get('action') == 'merge'))
