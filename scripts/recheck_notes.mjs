// Runs the current note check over the saved agent notes against the current queue, so a saved note is never
// trusted on an older check. Writes the check back into the notes file and puts each note on its row in queue.json.
// Usage: node recheck_notes.mjs <queue.json> <agent_notes.json>
import fs from 'node:fs';
import { check, namesIn } from './note_check.mjs';
const [queuePath, notesPath] = process.argv.slice(2);
const q = JSON.parse(fs.readFileSync(queuePath, 'utf8'));
const notes = JSON.parse(fs.readFileSync(notesPath, 'utf8'));
const names = namesIn(q.review_queue);
const byPair = new Map(q.review_queue.map((p) => [p.pair_id, p]));
const missing = notes.notes.filter((n) => !byPair.has(n.pair_id));
if (missing.length) { console.error(`${missing.length} saved notes are for pairs no longer in the queue: run the agent again (RUN_AGENT=1)`); process.exit(1); }
for (const n of notes.notes) if (!n.error) n.check = check(byPair.get(n.pair_id), n, names);
const ok = notes.notes.filter((n) => !n.error);
notes.summary.check_passed = ok.filter((n) => n.check.passed).length;
notes.summary.check_failed = ok.length - notes.summary.check_passed;
fs.writeFileSync(notesPath, JSON.stringify(notes, null, 1));
const byNote = new Map(notes.notes.map((n) => [n.pair_id, n]));
for (const p of q.review_queue) {
  const n = byNote.get(p.pair_id);
  p.agent = n ? { action: n.action ?? null, reason: n.reason ?? null, flags: n.flags ?? [], check: n.check ?? null, error: n.error ?? null } : null;
}
q.agent_summary = notes.summary;
fs.writeFileSync(queuePath, JSON.stringify(q, null, 1));
console.log(`note check: ${notes.summary.check_passed} passed, ${notes.summary.check_failed} failed`);
for (const n of ok.filter((x) => !x.check.passed)) console.log(`  ${n.a_id} / ${n.b_id}: ${n.check.issues.join('; ')}`);
