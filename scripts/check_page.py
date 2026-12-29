"""Read every number back out of the built page and compare it with the dbt table it names. Exits 1 on any difference.
Usage: check_page.py [page] (default: site/index.html)"""
import duckdb, json, os, re, sys
from html.parser import HTMLParser
here = os.path.join(os.path.dirname(__file__), '..')
page = open(sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, 'site', 'index.html')).read()
con = duckdb.connect(os.path.join(here, 'one_key.duckdb'), read_only=True)
one = lambda s, *a: con.execute(s, a).fetchall()

class Page(HTMLParser):
    def __init__(s): super().__init__(); s.nums, s.key, s.text = [], None, []
    def handle_starttag(s, tag, attrs):
        a = dict(attrs)
        if 'data-q' in a: s.key = (a['data-q'], a['data-f']); s.nums.append([*s.key, ''])
    def handle_endtag(s, tag):
        if tag == 'span': s.key = None
    def handle_data(s, d):
        s.text.append(d)
        if s.key: s.nums[-1][2] += d
p = Page(); p.feed(page); text = ' '.join(' '.join(p.text).split())
bad = []
for key, fmt, shown in p.nums:
    src, where = key.split('?'); table, col = src.split('.')
    cond = [kv.split('=', 1) for kv in where.split('&')]
    assert all(re.fullmatch(r'[a-z_]+', w) for w in (table, col, *(k for k, _ in cond))), key
    rows = one(f"select {col} from {table} where " + ' and '.join(f'cast({k} as varchar) = ?' for k, _ in cond), *(v for _, v in cond))
    want = None if len(rows) != 1 else f'{float(rows[0][0]) * 100:.1f}%' if fmt == 'pct' else f'{int(rows[0][0]):,}'
    if shown != want: bad.append(f'{key}: page says {shown}, table says {want}')
curve = json.loads(re.search(r'id="curve" type="application/json">(.*?)</script>', page, re.S).group(1))
want = [{'d': d, 'leads': l, 'booked': int(b)} for d, l, b in one('select window_days, leads, booked_leads from mart_booking_window_curve order by 1')]
if curve != want: bad.append('the limit slider: its numbers are not mart_booking_window_curve')
for sql, words in (('select count(*) from qa_booked_tag_without_job', 'calls the office tagged Booked'), ('select count(*) from review_queue', 'pairs wait for a person')):
    n = one(sql)[0][0]
    if f'{n} {words}' not in text: bad.append(f'page does not say "{n} {words}"')
if len(p.nums) < 20: bad.append(f'only {len(p.nums)} numbers are tied to a table')
print('\n'.join(bad) if bad else f'{len(p.nums)} numbers, the slider and both lists match the tables')
sys.exit(1 if bad else 0)
