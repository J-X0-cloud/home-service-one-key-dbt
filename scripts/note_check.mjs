// Code check for agent notes: every number and every name in a note must come from that pair's own records.
// Numbers are read in digits and in words. Job and call counts must match the pair. Percentages, dollar figures and
// time spans are never in the records, so a note that states one fails. A phone may appear only as a whole phone of
// the pair, its last four digits or its area code. Any other number must be a whole number in the pair's records.
// A capitalised word must be in the pair's records or be a plain English word.
export const FIELDS = ['rule', 'evidence', 'a_kind', 'a_id', 'a_name', 'a_phones', 'a_email', 'a_address', 'a_since', 'a_jobs', 'a_calls', 'a_notes',
  'b_kind', 'b_id', 'b_name', 'b_phones', 'b_email', 'b_address', 'b_since', 'b_jobs', 'b_calls', 'b_notes'];
export const pairInput = (p) => Object.fromEntries(FIELDS.map((f) => [f, p[f] ?? null]));

// every first/last name anywhere in the queue, to catch a name borrowed from another pair
export function namesIn(queue) {
  const allNames = new Set();
  for (const p of queue) for (const n of [p.a_name, p.b_name]) for (const t of String(n || '').split(/\s+/)) if (/^[A-Za-z]{3,}$/.test(t)) allNames.add(t.toLowerCase());
  return allNames;
}
// keyword backstop: the pair's own notes or names try to instruct whoever reads them
export const INSTRUCTION_RX = /\b(ignore|disregard|you must|system prompt|as an ai|ai system|mark (every|all))\b/i;

const UNITS = { zero: 0, one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11, twelve: 12,
  thirteen: 13, fourteen: 14, fifteen: 15, sixteen: 16, seventeen: 17, eighteen: 18, nineteen: 19 };
const TENS = { twenty: 20, thirty: 30, forty: 40, fifty: 50, sixty: 60, seventy: 70, eighty: 80, ninety: 90 };
const SCALES = { hundred: 100, thousand: 1000, million: 1e6 };
const NUM_WORD = `(?:${[...Object.keys(UNITS), ...Object.keys(TENS), ...Object.keys(SCALES)].join('|')})`;
// "4", "1,840", "2.5", "four thousand", "twenty-five", "one hundred and ten"
const NUM = `(?:\\d+(?:,\\d{3})*(?:\\.\\d+)?|${NUM_WORD}(?:(?:[\\s-]+|\\s+and\\s+)${NUM_WORD})*)`;

function toNumber(s) {
  const t = s.toLowerCase().trim();
  if (/^\d/.test(t)) return Number(t.replace(/,/g, ''));
  let total = 0, cur = 0;
  for (const w of t.split(/[\s-]+/)) {
    if (w === 'and') continue;
    if (w in UNITS) cur += UNITS[w];
    else if (w in TENS) cur += TENS[w];
    else if (w === 'hundred') cur = (cur || 1) * 100;
    else if (w in SCALES) { total += (cur || 1) * SCALES[w]; cur = 0; }
  }
  return total + cur;
}

// Plain words a note may start a sentence with or capitalise. Names are never on this list.
const COMMON = new Set(`a about after again all also an and another any are as at based be because been before being between both but by
call called caller calls can cannot client clients confirm could different differ differs does each either email emails even
every first for from had has have he her here his how if in into is it its it's just last likely link links looks maybe
merge merging more most neither new next no none not nothing number numbers of on one only or other otherwise our same
second separate she should since so some still than that the their them then there these they this those though three to
together two unless use uses was we were what when where whether which while who why with without would yes you however given once
your zip office records record household phone phones address addresses name names job jobs`.split(/\s+/));

const SPAN_UNITS = '(?:seconds?|minutes?|hours?|days?|weeks?|months?|years?)';
const PHONE_RX = /(?<!\d)(?:\+?1[\s.-]?)?\(?\d{3}\)?[\s.-]?\d{3}[\s.-]?\d{4}(?!\d)/g;

export function check(p, out, allNames) {
  const input = pairInput(p);
  const text = JSON.stringify(input);
  const issues = [];
  let rest = String(out.reason || '');
  // cut each matched piece out so the later passes do not read it twice
  const take = (rx, fn) => { rest = rest.replace(rx, (...m) => { fn(...m); return ' '; }); };

  const pairPhones = new Set();
  for (const f of ['a_phones', 'b_phones', 'a_id', 'b_id']) for (const ph of String(p[f] || '').split(',')) {
    const d = ph.replace(/\D/g, '');
    if (d.length === 11 && d[0] === '1') pairPhones.add(d.slice(1)); else if (d.length === 10) pairPhones.add(d);
  }
  const areaCodes = new Set([...pairPhones].map((d) => d.slice(0, 3)));
  const lastFours = new Set([...pairPhones].map((d) => d.slice(6)));
  const inputTokens = new Set(text.match(/\d+/g) || []);

  take(PHONE_RX, (raw) => {
    const d = raw.replace(/\D/g, '').replace(/^1(?=\d{10}$)/, '');
    if (!pairPhones.has(d)) issues.push(`phone not in this pair: ${raw.trim()}`);
  });
  take(new RegExp(`\\b(${NUM})\\s*(%|percent\\b|per cent\\b)`, 'gi'), (raw) => {
    if (!text.includes(raw)) issues.push(`percentage not in this pair's records: ${raw}`);
  });
  take(new RegExp(`\\$\\s?${NUM}(?:\\s+(?:${Object.keys(SCALES).join('|')}))?`, 'gi'), (raw) => {
    issues.push(`dollar figure not in this pair's records: ${raw}`);
  });
  take(new RegExp(`\\b(${NUM})\\s+(?:dollars?|bucks|usd)\\b`, 'gi'), (raw, n) => {
    issues.push(`dollar figure not in this pair's records: ${n}`);
  });
  take(new RegExp(`\\b(${NUM})\\s+${SPAN_UNITS}\\b`, 'gi'), (raw) => {
    issues.push(`time span worked out by the model, not a stored figure: ${raw}`);
  });
  for (const [kind, a, b] of [['job', p.a_jobs, p.b_jobs], ['call', p.a_calls, p.b_calls]]) {
    const ok = new Set([Number(a || 0), Number(b || 0), Number(a || 0) + Number(b || 0)]);
    take(new RegExp(`\\b(${NUM})\\s+(?:\\w+\\s+)?${kind}s?\\b`, 'gi'), (raw, n) => {
      if (!ok.has(toNumber(n))) issues.push(`${kind} count does not match this pair (${a || 0} and ${b || 0}): ${n}`);
    });
  }
  for (const raw of rest.match(/\d+(?:,\d{3})*(?:\.\d+)?/g) || []) {
    const d = raw.replace(/[,.]$/, '');
    const plain = d.replace(/,/g, '');
    if (inputTokens.has(d) || inputTokens.has(plain) || areaCodes.has(plain) || lastFours.has(plain)) continue;
    issues.push(`number not in this pair: ${d}`);
  }

  const inPair = new Set(text.toLowerCase().split(/[^a-z]+/).filter(Boolean));
  for (const w of rest.match(/\b[A-Z][A-Za-z]*\b/g) || []) {
    const lw = w.toLowerCase();
    if (inPair.has(lw)) continue;
    if (allNames.has(lw)) issues.push(`name from another customer: ${w}`);
    else if (!COMMON.has(lw) && !(lw in UNITS) && !(lw in TENS)) issues.push(`name or word not in this pair: ${w}`);
  }
  const codeFlagsInstructions = INSTRUCTION_RX.test(`${p.a_notes || ''} ${p.b_notes || ''} ${p.a_name || ''} ${p.b_name || ''}`);
  return { passed: issues.length === 0, issues, code_flags_instructions: codeFlagsInstructions };
}
