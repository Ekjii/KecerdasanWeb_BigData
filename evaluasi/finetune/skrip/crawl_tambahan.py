"""Crawl komentar tambahan Krisis RAM untuk data latih, lewat API resmi yang sama dengan app Sentimen Lab:
HN Algolia, YouTube Data API v3, Bluesky (api.bsky.app), Mastodon (mastodon.social).
API key YouTube dibaca dari config app dan TIDAK pernah dicetak."""
import json, os, re, html, time, urllib.parse, urllib.request, hashlib, sys
sys.path.insert(0, os.path.expanduser('~/.cache/krisis-ram-ft'))
from prompt import cfg, W

KEY = json.load(open(os.path.expanduser('~/Library/Application Support/SentimenLab/config.json')))['youtubeApiKey']
SEJAK = '2025-01-01'
TERMS = [t.lower() for t in cfg['filterTerms']]
PAT = re.compile('|'.join(r'\b' + re.escape(t) + r'\b' for t in TERMS), re.I)
UA = {'User-Agent': 'SentimenLab-riset/1.0'}


def get(url, tries=3):
    for i in range(tries):
        try:
            return json.load(urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=30))
        except Exception as e:
            err = e; time.sleep(2 * (i + 1))
    raise err


def strip(s):
    s = re.sub(r'<p>|<br\s*/?>', ' ', s or '')
    s = re.sub(r'<[^>]+>', '', s)
    return re.sub(r'\s+', ' ', html.unescape(s)).strip()


out, seen = [], set()


def add(id_, source, judul, isi, tanggal):
    k = re.sub(r'\W+', '', isi.lower())[:120]
    if id_ in seen or k in seen or len(isi) < 25 or not PAT.search(isi + ' ' + judul):
        return
    seen.add(id_); seen.add(k)
    out.append(dict(id=id_, source=source, judul=judul, isi=isi[:1500], tanggal=tanggal, kategori='Komentar'))


def q(base, **p):
    return base + '?' + urllib.parse.urlencode(p)


# --- Hacker News: story per keyword -> komentar
t0 = int(time.mktime(time.strptime(SEJAK, '%Y-%m-%d')))
stories = {}
for kw in cfg['keywordsEN']:
    j = get(q('https://hn.algolia.com/api/v1/search', query=kw, tags='story', hitsPerPage=40,
              numericFilters=f'created_at_i>{t0},num_comments>=10'))
    for h in j['hits']:
        stories[h['objectID']] = h.get('title') or ''
print('HN story', len(stories), flush=True)
for sid, title in list(stories.items())[:80]:
    j = get(q('https://hn.algolia.com/api/v1/search', tags=f'comment,story_{sid}', hitsPerPage=300))
    for h in j['hits']:
        txt = strip(h.get('comment_text'))
        if 80 <= len(txt) <= 2500:
            add('hn_c_' + h['objectID'], 'Hacker News (Comment)', strip(h.get('story_title') or title), txt, (h.get('created_at') or '')[:10])
print('setelah HN', len(out), flush=True)

# --- YouTube: video per keyword -> komentar
vids = {}
for kw, lang in [(k, 'en') for k in cfg['keywordsEN']] + [(k, 'id') for k in cfg['keywordsID']]:
    try:
        j = get(q('https://www.googleapis.com/youtube/v3/search', part='snippet', q=kw, type='video', maxResults=6,
                  publishedAfter=SEJAK + 'T00:00:00Z', relevanceLanguage=lang, key=KEY))
    except Exception as e:
        print('YouTube search gagal:', type(e).__name__, flush=True); break
    for it in j.get('items', []):
        vids[it['id']['videoId']] = html.unescape(it['snippet']['title'])
print('YouTube video', len(vids), flush=True)
for vid, title in vids.items():
    try:
        j = get(q('https://www.googleapis.com/youtube/v3/commentThreads', part='snippet', videoId=vid, maxResults=100,
                  order='relevance', textFormat='plainText', key=KEY))
    except Exception:
        continue
    for it in j.get('items', []):
        s = it['snippet']['topLevelComment']['snippet']
        add('yt_' + it['id'], 'YouTube', title, re.sub(r'\s+', ' ', s.get('textDisplay', '')).strip(), s.get('publishedAt', '')[:10])
print('setelah YouTube', len(out), flush=True)

# --- Bluesky
for kw, lang in [(k, 'en') for k in cfg['keywordsEN']] + [(k, 'id') for k in cfg['keywordsID']]:
    cur = None
    for _ in range(3):
        p = dict(q=kw, limit=100, sort='top', lang=lang, since=SEJAK + 'T00:00:00Z')
        if cur: p['cursor'] = cur
        try:
            j = get(q('https://api.bsky.app/xrpc/app.bsky.feed.searchPosts', **p))
        except Exception:
            break
        for po in j.get('posts', []):
            rec = po.get('record', {})
            add('bs_' + hashlib.md5(po['uri'].encode()).hexdigest()[:12], 'Bluesky', f'Postingan Bluesky tentang “{kw}”',
                re.sub(r'\s+', ' ', rec.get('text', '')).strip(), (rec.get('createdAt') or '')[:10])
        cur = j.get('cursor')
        if not cur: break
print('setelah Bluesky', len(out), flush=True)

# --- Mastodon
tags = []
for k in cfg['keywordsID'] + cfg['keywordsEN']:
    t = re.sub('[^a-z0-9]', '', k.lower())
    if len(t) >= 3 and t not in tags: tags.append(t)
for t in tags[:12]:
    mx = None
    for _ in range(4):
        try:
            arr = get(f'https://mastodon.social/api/v1/timelines/tag/{t}?limit=40' + (f'&max_id={mx}' if mx else ''))
        except Exception:
            break
        if not arr: break
        mx = arr[-1]['id']
        for st in arr:
            if (st.get('created_at') or '')[:10] >= SEJAK:
                add('md_' + st['id'], 'Mastodon', f'Postingan Mastodon #{t}', strip(st.get('content')), st['created_at'][:10])
print('setelah Mastodon', len(out), flush=True)

json.dump(out, open(f'{W}/crawl_tambahan.json', 'w'), ensure_ascii=False)
print('total', len(out))
