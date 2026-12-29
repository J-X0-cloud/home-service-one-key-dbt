"""Write the shop owner's page from the tables dbt built. Usage: build_page.py [out_dir] (default: site)
One self-contained file, no server and nothing loaded from elsewhere. Every number carries the table, column and row
it came from (data-q), and scripts/check_page.py reads each one back out of the page and compares it with the table."""
import duckdb, html, json, os, sys, datetime as dt
here = os.path.join(os.path.dirname(__file__), '..')
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, 'site')
con = duckdb.connect(os.path.join(here, 'one_key.duckdb'), read_only=True)
q = lambda s, *a: con.execute(s, a).fetchall()
esc = lambda s: html.escape(str(s if s is not None else ''))
FMT = {'int': lambda v: f'{int(v):,}', 'pct': lambda v: f'{float(v) * 100:.1f}%'}

def val(table, col, **where):
    cond = ' and '.join(f'{k} = ?' for k in where) or 'true'
    rows = q(f'select {col} from {table} where {cond}', *where.values())
    assert len(rows) == 1, (table, col, where, len(rows))
    return rows[0][0]
def num(table, col, fmt='int', **where):
    key = f'{table}.{col}?' + '&'.join(f'{k}={v}' for k, v in where.items())
    return f'<span data-q="{esc(key)}" data-f="{fmt}">{FMT[fmt](val(table, col, **where))}</span>'

ONE = dict(method='one_customer_key')
R = 'mart_booking_rate'
months = [m for (m,) in q(f"select period from {R} where method = 'one_customer_key' and period <> 'all' order by period")]
month_name = lambda m: dt.date.fromisoformat(m + '-01').strftime('%B')
types = [t for (t,) in q("select job_type from mart_booked_by_job_type where method = 'one_customer_key' order by case job_type when 'repair' then 1 when 'install' then 2 else 3 end")]
TYPE_NAME = {'repair': 'Repairs', 'install': 'Installs', 'other': 'Everything else'}
default = int(val(R, 'default_window_days', period='all', **ONE))
curve = [{'d': d, 'leads': l, 'booked': int(b)} for d, l, b in q('select window_days, leads, booked_leads from mart_booking_window_curve order by window_days')]
first, last = q('select min(start_time_local), max(start_time_local) from stg_callrail__calls')[0]
day = lambda s: dt.datetime.fromisoformat(s).strftime('%b %-d')
year = dt.datetime.fromisoformat(last).year
built = dt.datetime.fromisoformat(json.load(open(os.path.join(here, 'target', 'run_results.json')))['metadata']['generated_at'].replace('Z', '+00:00')).strftime('%b %-d, %Y')

def bars(rows, top):
    """rows: (label html, value, value html, tooltip). Plain HTML bars, so they wrap and scale on a phone."""
    return '<div class="bars">' + ''.join(
        f'<div class="row" tabindex="0" data-tip="{esc(tip)}"><div class="lab">{lab}</div>'
        f'<div class="track"><i style="width:{100 * float(v) / top:.2f}%"></i><b>{vh}</b></div></div>' for lab, v, vh, tip in rows) + '</div>'

month_rows = []
for m in months:
    v = {c: val(R, c, period=m, **ONE) for c in ('booking_rate', 'leads', 'booked_leads')}
    month_rows.append((month_name(m), v['booking_rate'], num(R, 'booking_rate', 'pct', period=m, **ONE), f"{month_name(m)}: {int(v['booked_leads'])} of {v['leads']} leads booked"))
type_rows = []
T = 'mart_booked_by_job_type'
for t in types:
    w, b, j = (int(val(T, c, job_type=t, **ONE)) for c in ('window_days', 'booked_leads', 'jobber_jobs'))
    type_rows.append((f'{TYPE_NAME[t]}<small>within {num(T, "window_days", job_type=t, **ONE)} days</small>', b, num(T, 'booked_leads', job_type=t, **ONE), f'{TYPE_NAME[t]}: {b} booked leads. {j} jobs of this type in Jobber.'))

month_table = ''.join(f"<tr><th scope=row>{month_name(m)}</th><td>{num(R, 'leads', period=m, **ONE)}</td><td>{num(R, 'booked_leads', period=m, **ONE)}</td><td>{num(R, 'booking_rate', 'pct', period=m, **ONE)}</td></tr>" for m in months)
calls = q("""select k.start_time_local, k.caller_name_norm, k.phone_e164, q.n_calls from qa_booked_tag_without_job q
             join stg_callrail__calls k using (call_id) order by k.start_time_local""")
phone = lambda p: f'({p[2:5]}) {p[5:8]}-{p[8:]}' if p and len(p) == 12 else 'No number'
call_rows = [f'<tr><td>{day(s)}</td><td>{esc(n.title() if n else "Name not shown")}</td><td class="nw">{esc(phone(p))}</td><td>{c}</td></tr>' for s, n, p, c in calls]
WHY = {'caller_name_matches_client': 'A caller whose name matches a customer, from a number not on file',
       'same_address_name_differs': 'Two customers at one address with different names',
       'shared_phone_different_households': 'One phone number on two different households'}
pairs = q('select rule, count(*) from review_queue group by rule order by count(*) desc')
table = lambda head, body: f'<div class="scroll"><table><thead><tr>{"".join(f"<th scope=col>{h}</th>" for h in head)}</tr></thead><tbody>{body}</tbody></table></div>'

# the curve, drawn once here; the script only moves the marker
X0, X1, Y0, Y1 = 34, 588, 190, 14
top = 50
x = lambda d: X0 + (X1 - X0) * d / curve[-1]['d']
y = lambda c: Y0 - (Y0 - Y1) * (100 * c['booked'] / c['leads']) / top
line = ' '.join(f'{x(c["d"]):.1f},{y(c):.1f}' for c in curve)
grid = ''.join(f'<line x1="{X0}" x2="{X1}" y1="{Y0 - (Y0 - Y1) * p / top:.1f}" y2="{Y0 - (Y0 - Y1) * p / top:.1f}"/><text x="{X0 - 6}" y="{Y0 - (Y0 - Y1) * p / top + 4:.1f}" text-anchor="end">{p}%</text>' for p in range(0, top + 1, 10))
ticks = ''.join(f'<text x="{x(d):.1f}" y="{Y0 + 18}" text-anchor="middle">{d}</text>' for d in range(0, curve[-1]['d'] + 1, 5))
now = curve[default]
page = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Booking rate, sample HVAC shop</title>
<style>
:root{{color-scheme:light;--page:#f6f6f4;--card:#fff;--ink:#191919;--soft:#5f5f5f;--line:#e3e3df;--bar:#257de0;--note:#fff6df;--note-ink:#5b4300}}
@media (prefers-color-scheme:dark){{:root{{color-scheme:dark;--page:#111;--card:#191919;--ink:#efefef;--soft:#a6a6a6;--line:#303030;--bar:#338ced;--note:#2c2410;--note-ink:#f1d991}}}}
*{{box-sizing:border-box}}body{{margin:0;background:var(--page);color:var(--ink);font:16px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}}
main{{max-width:1040px;margin:0 auto;padding:28px 20px 56px}}header{{display:flex;flex-wrap:wrap;gap:6px 20px;justify-content:space-between;align-items:baseline}}
h1{{font-size:20px;margin:0}}h2{{font-size:17px;margin:0 0 2px}}p{{margin:0}}.soft,small{{color:var(--soft)}}small{{display:block;font-size:13px}}
.note{{background:var(--note);color:var(--note-ink);padding:9px 14px;border-radius:8px;font-size:14px;margin:16px 0}}
section{{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:22px;min-width:0}}
.grid{{display:grid;grid-template-columns:1fr 1fr;gap:16px;margin-top:16px}}.wide{{grid-column:1/-1}}
.hero{{display:flex;flex-wrap:wrap;gap:10px 36px;align-items:center}}.big{{font-size:68px;line-height:1;font-weight:650;letter-spacing:-.03em}}.hero p{{max-width:52ch}}.hero .lead{{font-size:19px}}
.bars{{margin-top:16px;display:grid;gap:14px}}.row{{display:grid;grid-template-columns:128px 1fr;gap:12px;align-items:center;border-radius:6px}}
.track{{display:flex;align-items:center;gap:8px;border-left:1px solid var(--line);padding-right:52px}}.track i{{height:22px;background:var(--bar);border-radius:0 4px 4px 0;flex:none}}.track b{{font-weight:600;margin-right:-52px}}
table{{border-collapse:collapse;width:100%;font-size:14px;font-variant-numeric:tabular-nums}}th,td{{text-align:left;padding:7px 14px 7px 0;border-bottom:1px solid var(--line);font-weight:400}}thead th{{color:var(--soft);font-size:13px}}.nw{{white-space:nowrap}}.scroll{{overflow-x:auto}}
details{{margin-top:14px}}summary{{cursor:pointer;font-size:14px;color:var(--soft)}}
svg{{display:block;width:100%;height:auto;margin-top:12px;overflow:visible}}svg text{{fill:var(--soft);font-size:12px}}svg .g line{{stroke:var(--line)}}
.pick{{display:flex;flex-wrap:wrap;gap:8px 18px;align-items:center;margin-top:14px}}input[type=range]{{flex:1 1 220px;accent-color:var(--bar);height:28px}}output{{font-weight:600}}
#tip{{position:fixed;pointer-events:none;background:var(--ink);color:var(--card);padding:6px 10px;border-radius:6px;font-size:13px;max-width:260px;opacity:0;transition:opacity .1s;z-index:2}}
:focus-visible{{outline:2px solid var(--bar);outline-offset:3px}}ul{{margin:10px 0 0;padding-left:18px}}li{{margin:5px 0}}
@media (max-width:760px){{main{{padding:18px 14px 40px}}.grid{{grid-template-columns:minmax(0,1fr)}}section{{padding:18px}}.big{{font-size:56px}}.row{{grid-template-columns:104px 1fr}}svg text{{font-size:17px}}}}
</style></head><body><main>
<header><h1>Booking rate</h1><p class="soft">Sample HVAC shop, {day(first)} to {day(last)}, {year}</p></header>
<p class="note">This is sample data for a made-up shop. The people, phone numbers and jobs are not real. Built {built}.</p>
<section class="hero"><div class="big">{num(R, 'booking_rate', 'pct', period='all', **ONE)}</div>
<div><p class="lead">{num(R, 'booked_leads', period='all', **ONE)} of {num(R, 'leads', period='all', **ONE)} leads turned into a booked job.</p>
<p class="soft">{num(R, 'leads_not_booked', period='all', **ONE)} did not. Counting by phone number alone shows {num(R, 'booking_rate', 'pct', period='all', method='phone_only')} of {num(R, 'leads', period='all', method='phone_only')} leads, because one customer who calls from two numbers is counted twice.</p></div></section>
<div class="grid">
<section><h2>By month</h2><p class="soft">Share of leads that booked</p>{bars(month_rows, 0.6)}
<details><summary>See the counts</summary>{table(['Month', 'Leads', 'Booked', 'Rate'], month_table)}</details></section>
<section><h2>What they booked</h2><p class="soft">Booked leads by type of job, and how soon after the last call the job has to be created to count</p>{bars(type_rows, max(r[1] for r in type_rows) * 1.05)}</section>
<section class="wide"><h2>How long should a job have to count?</h2>
<p class="soft">Repairs and installs keep their own limits. Move the limit for every other job and see what the booking rate becomes.</p>
<div class="pick"><label for="d">Limit for other jobs</label><input id="d" type="range" min="0" max="{curve[-1]['d']}" value="{default}"><output id="o" for="d">{default} days: {100 * now['booked'] / now['leads']:.1f}%, {now['booked']} of {now['leads']} leads</output></div>
<svg viewBox="0 0 600 214" role="img" aria-label="Booking rate by the limit for other jobs, from {curve[0]['d']} to {curve[-1]['d']} days. It rises from {100 * curve[0]['booked'] / curve[0]['leads']:.1f}% to {100 * curve[-1]['booked'] / curve[-1]['leads']:.1f}%."><g class="g">{grid}{ticks}</g>
<polyline points="{line}" fill="none" stroke="var(--bar)" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>
<line id="v" x1="{x(default):.1f}" x2="{x(default):.1f}" y1="{Y1}" y2="{Y0}" stroke="var(--soft)"/><circle id="c" cx="{x(default):.1f}" cy="{y(now):.1f}" r="6" fill="var(--bar)" stroke="var(--card)" stroke-width="2"/></svg>
<p class="soft" style="font-size:13px">Days after the last call. The report above uses {default}.</p></section>
<section><h2>Marked booked, but no job found</h2><p class="soft">{len(calls)} calls the office tagged Booked have no job in Jobber that fits. Worth a look: the job may never have been entered.</p>
{table(['Call', 'Caller', 'Number', 'Calls'], ''.join(call_rows[:6]))}<details><summary>Show the other {len(call_rows) - 6}</summary>{table(['Call', 'Caller', 'Number', 'Calls'], ''.join(call_rows[6:]))}</details></section>
<section><h2>Possible duplicate customers</h2><p class="soft">{sum(n for _, n in pairs)} pairs wait for a person to decide. Nothing is merged on a guess.</p>
{table(['Why it was held', 'Pairs'], ''.join(f'<tr><td>{WHY.get(r, esc(r))}</td><td>{n}</td></tr>' for r, n in pairs))}</section>
<section class="wide"><h2>How this is counted</h2><ul>
<li>A lead is one customer's run of calls. A gap of more than 30 days starts a new lead.</li>
<li>A lead is booked when a job for the same customer is created in time: a repair within {num(T, 'window_days', job_type='repair', **ONE)} days of the last call, an install within {num(T, 'window_days', job_type='install', **ONE)}, anything else within {num(T, 'window_days', job_type='other', **ONE)}.</li>
<li>Calls come from CallRail and jobs from Jobber, matched into one record per customer.</li></ul></section>
</div></main><div id="tip" role="status"></div>
<script id="curve" type="application/json">{json.dumps(curve)}</script>
<script>
const C=JSON.parse(document.getElementById('curve').textContent),$=i=>document.getElementById(i),tip=$('tip'),X=d=>{X0}+{X1 - X0}*d/{curve[-1]['d']},Y=c=>{Y0}-{Y0 - Y1}*(100*c.booked/c.leads)/{top};
$('d').addEventListener('input',e=>{{const c=C[+e.target.value];$('o').textContent=`${{c.d}} ${{c.d==1?'day':'days'}}: ${{(100*c.booked/c.leads).toFixed(1)}}%, ${{c.booked}} of ${{c.leads}} leads`;$('c').setAttribute('cx',X(c.d));$('c').setAttribute('cy',Y(c));$('v').setAttribute('x1',X(c.d));$('v').setAttribute('x2',X(c.d))}});
const show=(r,x,y)=>{{tip.textContent=r.dataset.tip;tip.style.opacity=1;tip.style.left=Math.min(x+12,innerWidth-tip.offsetWidth-8)+'px';tip.style.top=(y+14)+'px'}},hide=()=>tip.style.opacity=0;
document.querySelectorAll('[data-tip]').forEach(r=>{{r.addEventListener('pointermove',e=>show(r,e.clientX,e.clientY));r.addEventListener('pointerleave',hide);r.addEventListener('focus',()=>{{const b=r.getBoundingClientRect();show(r,b.left+120,b.bottom-10)}});r.addEventListener('blur',hide)}});
</script></body></html>
"""
os.makedirs(out, exist_ok=True)
open(os.path.join(out, 'index.html'), 'w').write(page)
print('wrote', os.path.normpath(os.path.join(out, 'index.html')), f'({page.count("data-q=")} numbers tied to their tables)')
