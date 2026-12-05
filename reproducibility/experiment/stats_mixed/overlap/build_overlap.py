# -*- coding: utf-8 -*-
"""Build the three-lens overlap dataset (four measures, all THREE lenses required).

Definitions (positions fixed at top-100, x = 100; stopwords do not count as hits but
keep their positions, so denominators stay 300 / 100):

  m1 cross-language, unordered:
      a position is covered when its content token has a same-or-translated content
      partner in EACH of the other two lens lists; score = covered positions / 300.
  m2 cross-language, ordered:
      rank k counts when all three tokens are content and same-or-translated;
      score = hits / 100.
  m3 identical-string, unordered:
      multiset intersection of identical content tokens across the three lists
      (sum of min counts); score = that sum / 100.
  m4 identical-string, ordered:
      rank k counts when all three content tokens are identical; score = hits / 100.

Two variants:
  stw  = stopword-excluded content words (primary)
  all  = every letter-bearing token (diagnostic / old-style comparison)

Output: data/overlap_item.csv
"""
import glob
import json
import os
import pickle
import sys
import time
from collections import Counter, defaultdict

import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
EXP = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, EXP)
import bilingual_align as A  # noqa: E402

P300 = os.path.join(EXP, 'RESULT', 'PROBE300')
TAGS = ['gemma4-e2b', 'gemma4-e4b', 'gemma4-12b', 'qwen3-0.6b', 'qwen3-4b', 'qwen3-8b', 'qwen3-14b', 'qwen3.5-0.8b', 'qwen3.5-2b', 'qwen3.5-9b', 'qwen3.6-27b', 'qwen3.8-27b', 'arete-27b']
LENS_FILE = [('wikitext', 'en'), ('zhwiki', 'zh'), ('ruwiki', 'ru')]
PROMPTS = ['en', 'zh', 'ru']

nrm, is_lang, lang_of = A.nrm, A._is_language, A._lang
STOP = {}
for lg in ['en', 'zh', 'ru']:
    p = os.path.join(HERE, 'stopwords_%s.txt' % lg)
    STOP[lg] = set(x.strip() for x in open(p, encoding='utf-8') if x.strip())

_nrm_cache = {}


def N(t):
    v = _nrm_cache.get(t)
    if v is None:
        v = nrm(t)
        _nrm_cache[t] = v
    return v


def token_lang(t):
    return lang_of(t)


def is_content(t, use_stop):
    if not is_lang(t):
        return False
    if not use_stop:
        return True
    lg = token_lang(t)
    return t not in STOP.get(lg, ())


def files_for(tag):
    out = []
    for lens, lg in LENS_FILE:
        for pr in PROMPTS:
            p = os.path.join(P300, 'PROBE300_%s_%s_%s_raw.json' % (tag, lens, pr))
            out.append((lens, lg, pr, p))
    return out


def load_cell(path):
    """{(item_key, layer): [normalised tokens]} for one (tag, lens, prompt) file."""
    d = json.load(open(path, encoding='utf-8'))
    out = {}
    for r in d['results']:
        key = r['key']
        for lay in r['layers']:
            if lay['L'] == 0:
                continue
            out[(key, lay['L'])] = [N(t) for t in lay['j_top100']]
    return out


# ---------------- concept map ----------------

def collect_vocab():
    vocab = set()
    for tag in TAGS:
        for _, _, _, p in files_for(tag):
            d = json.load(open(p, encoding='utf-8'))
            for r in d['results']:
                for lay in r['layers']:
                    if lay['L'] == 0:
                        continue
                    for t in lay['j_top100']:
                        vocab.add(N(t))
    return vocab


class UF:
    def __init__(self, n):
        self.p = list(range(n))

    def find(self, x):
        p = self.p
        while p[x] != x:
            p[x] = p[p[x]]
            x = p[x]
        return x

    def union(self, a, b):
        ra, rb = self.find(a), self.find(b)
        if ra != rb:
            self.p[rb] = ra


def build_concept_map(vocab):
    V = sorted(vocab)
    idx = {t: i for i, t in enumerate(V)}
    uf = UF(len(V))

    # direct dictionary translations (each token is unioned with its listed translations)
    for t in V:
        i = idx[t]
        for u in A._TRANS.get(t, ()):
            j = idx.get(u)
            if j is not None:
                uf.union(i, j)

    # hub sharing: all tokens sharing a hub word form one class
    hub_index = defaultdict(list)
    for t in V:
        i = idx[t]
        for h in A._HUBS.get(t, ()):
            hub_index[h].append(i)
    for h, ids in hub_index.items():
        base = ids[0]
        for j in ids[1:]:
            uf.union(base, j)

    # morphological stripping: t inherits the class of its stripped core.
    # The core's class already contains its direct translations and hub siblings
    # (they were merged above), so one representative per relation is enough.
    for t in V:
        i = idx[t]
        if not A._has_cjk(t):
            continue
        for c in A._core_forms(t):
            j = idx.get(c)
            if j is not None:
                uf.union(i, j)
                continue
            targets = [idx[u] for u in A._TRANS.get(c, ()) if u in idx]
            if targets:
                uf.union(i, targets[0])
                continue
            for h in A._HUBS.get(c, ()):
                ids = hub_index.get(h)
                if ids:
                    uf.union(i, ids[0])
                    break

    cid = {t: uf.find(idx[t]) for t in V}
    return cid


# ---------------- overlap measures ----------------

def triple_measures(tokens, cid, use_stop):
    """tokens = [list100, list100, list100]; returns (m1_num, m2, m3, m4, content_pos_total)."""
    content = [[is_content(t, use_stop) for t in lst] for lst in tokens]
    ids = [[cid[t] if c else None for t, c in zip(lst, cf)]
           for lst, cf in zip(tokens, content)]
    sets = [set(x for x in row if x is not None) for row in ids]

    # m1: covered positions across the three lists (partner in BOTH other lists)
    covered = 0
    for l in range(3):
        o1, o2 = [x for x in range(3) if x != l]
        for x in ids[l]:
            if x is not None and x in sets[o1] and x in sets[o2]:
                covered += 1
    # m2: same rank, all content, same concept
    m2 = 0
    # m4: same rank, all content, identical string
    m4 = 0
    for k in range(100):
        if content[0][k] and content[1][k] and content[2][k]:
            if ids[0][k] == ids[1][k] == ids[2][k]:
                m2 += 1
            if tokens[0][k] == tokens[1][k] == tokens[2][k]:
                m4 += 1
    # m3: identical-string multiset intersection of content tokens
    c0 = Counter(t for t, c in zip(tokens[0], content[0]) if c)
    c1 = Counter(t for t, c in zip(tokens[1], content[1]) if c)
    c2 = Counter(t for t, c in zip(tokens[2], content[2]) if c)
    m3 = sum(min(c0[t], c1[t], c2[t]) for t in set(c0) | set(c1) | set(c2))
    pos = sum(sum(cf) for cf in content)
    return covered, m2, m3, m4, pos


def main():
    t0 = time.time()
    cache = os.path.join(HERE, '..', 'data', 'concept_map.pkl')
    vocab = collect_vocab()
    print('vocab size: %d  (%.0fs)' % (len(vocab), time.time() - t0), flush=True)
    if os.path.isfile(cache):
        with open(cache, 'rb') as fh:
            blob = pickle.load(fh)
        if blob.get('n') == len(vocab):
            cid = blob['cid']
            print('loaded cached concept map', flush=True)
        else:
            cid = build_concept_map(vocab)
            pickle.dump({'n': len(vocab), 'cid': cid}, open(cache, 'wb'))
    else:
        cid = build_concept_map(vocab)
        pickle.dump({'n': len(vocab), 'cid': cid}, open(cache, 'wb'))
    print('concept map ready: %d concepts (%.0fs)' % (
        len(set(cid.values())), time.time() - t0), flush=True)

    rows = []
    for tag in TAGS:
        cells = {}
        for lens, lg, pr, path in files_for(tag):
            cells[(lens, pr)] = load_cell(path)
        for pr in PROMPTS:
            d = {lg: cells[(lens, pr)] for lens, lg in LENS_FILE}
            keys = set(d['en']) & set(d['zh']) & set(d['ru'])
            agg = defaultdict(lambda: [0] * 10)  # n_layers, m1..m4 stw, m1..m4 all, pos
            for (key, layer) in keys:
                toks = [d['en'][(key, layer)], d['zh'][(key, layer)], d['ru'][(key, layer)]]
                a1, a2, a3, a4, pos = triple_measures(toks, cid, True)
                b1, b2, b3, b4, _ = triple_measures(toks, cid, False)
                rec = agg[key]
                rec[0] += 1
                rec[1] += a1; rec[2] += a2; rec[3] += a3; rec[4] += a4
                rec[5] += b1; rec[6] += b2; rec[7] += b3; rec[8] += b4
                rec[9] += pos
            for key, r in agg.items():
                n = r[0]
                if not n:
                    continue
                it, ix = key.split('#') if '#' in key else (key, '')
                rows.append(dict(tag=tag, prompt_lang=pr, item_type=it, item_idx=ix,
                                 n_layers=n,
                                 m1_stw=r[1], m1_all=r[5], m2_stw=r[2], m2_all=r[6],
                                 m3_stw=r[3], m3_all=r[7], m4_stw=r[4], m4_all=r[8],
                                 content_pos=r[9]))
        print('built', tag, '(%.0fs)' % (time.time() - t0), flush=True)

    out = pd.DataFrame(rows)
    den1 = out.n_layers * 300
    den2 = out.n_layers * 100
    for m in ['m1', 'm2', 'm3', 'm4']:
        for v in ['stw', 'all']:
            den = den1 if m == 'm1' else den2
            out[m + '_' + v + '_den'] = den
            out[m + '_' + v + '_rate'] = out[m + '_' + v] / den
    out['content_density'] = out.content_pos / (out.n_layers * 3 * 100)
    os.makedirs(os.path.join(HERE, '..', 'data'), exist_ok=True)
    out.to_csv(os.path.join(HERE, '..', 'data', 'overlap_item.csv'), index=False)
    print('rows %d; wrote data/overlap_item.csv (%.0fs)' % (len(out), time.time() - t0))
    for m in ['m1', 'm2', 'm3', 'm4']:
        print('%-3s stw mean=%.4f  all mean=%.4f' % (
            m, out[m + '_stw_rate'].mean(), out[m + '_all_rate'].mean()))
    print('content density: %.3f' % out.content_density.mean())


if __name__ == '__main__':
    main()
