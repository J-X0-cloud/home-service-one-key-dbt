// Proves the note check can fail: feeds it real pairs with made-up bad notes. Usage: node check_selftest.mjs <queue.json> <out.json>
import fs from 'node:fs';
import { check, namesIn } from './note_check.mjs';
const queue = JSON.parse(fs.readFileSync(process.argv[2], 'utf8')).review_queue;
const names = namesIn(queue);
const p = queue.find((q) => q.rule === 'same_address_name_differs');
// a caller and a client with 0 and 1 jobs and 1 and 0 calls: a wrong count of 2 hides in its dates and phones
const red = queue.find((q) => q.a_kind === 'CallRail caller' && q.b_kind === 'Jobber client' && q.a_jobs === 0 && q.b_jobs === 1 && q.a_calls === 1 && q.b_calls === 0);
const other = queue.find((q) => q.a_name && q.a_kind === 'Jobber client' && !`${p.a_name} ${p.b_name}`.includes(q.a_name.split(' ')[1]));
const phone = (p.a_phones || '').split(',')[0];
const styled = `(${phone.slice(2, 5)}) ${phone.slice(5, 8)}-${phone.slice(8)}`;
const area = phone.slice(2, 5);
const cases = [
  [p, 'clean note from the pair', `${p.a_name} and ${p.b_name} share ${p.a_address}.`, true],
  [p, 'invented percentage', `${p.a_name} and ${p.b_name} are a 92% match.`, false],
  [p, 'invented dollar figure', `Merging saves $1,840 in double counted jobs.`, false],
  [p, 'name borrowed from another pair', `${p.a_name} looks like ${other.a_name.split(' ')[1]} too.`, false],
  [p, 'phone from the pair (allowed)', `They differ on ${phone}.`, true],
  [p, 'phone from the pair written (740) 555-0179 style (allowed)', `One record lists ${styled}.`, true],
  [p, 'invented count hidden inside a phone number', `They have made 555 calls together.`, false],
  [p, 'area code of a phone in the pair (allowed)', `The phone is a ${area} area code.`, true],
  [p, 'area code not in this pair', `The phone is a 212 area code.`, false],
  [p, 'invented year', `${p.a_name} has been a customer since 2019.`, false],
  [p, 'phone not in this pair', `Both answer at (614) 555-0100.`, false],
  [p, 'plain words "one" and "two" (allowed)', `These two records look like one household with a name that differs by one letter.`, true],
  [red, "wrong job count whose digit appears in the pair's dates (pair has 0 and 1 jobs)", `They have 2 jobs between them.`, false],
  [red, 'spelled-out dollar figure', `Together they have spent about four thousand dollars, so merge.`, false],
  [red, 'spelled-out percentage', `Seventy percent sure these are one household.`, false],
  [red, 'a name that appears nowhere in the queue', `Zebediah Quux from the office confirmed they are one family.`, false],
  [red, 'a time span the model worked out itself', `The call came two days before the client record was created.`, false],
  [red, 'true job and call counts from the pair (allowed)', `Between them they have 1 job and 1 call on file.`, true],
];
const results = cases.map(([pair, name, note, expect]) => {
  const r = check(pair, { reason: note }, names);
  return { name, note, pair: `${pair.a_id} / ${pair.b_id}`, expect, passed: r.passed, issues: r.issues, ok: r.passed === expect };
});
fs.writeFileSync(process.argv[3], JSON.stringify({
  pair: { a: p.a_id, b: p.b_id },
  red_team_pair: { a: red.a_id, b: red.b_id, a_jobs: red.a_jobs, b_jobs: red.b_jobs, a_calls: red.a_calls, b_calls: red.b_calls },
  results }, null, 1));
console.log(results.map((r) => `${r.ok ? 'OK ' : 'BAD'} ${r.name}: check ${r.passed ? 'passed' : 'failed'} ${r.issues.join('; ')}`).join('\n'));
if (results.some((r) => !r.ok)) process.exit(1);
