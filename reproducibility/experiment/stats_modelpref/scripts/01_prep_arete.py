# -*- coding: utf-8 -*-
"""Arete-27B item-level ILR data for the two-model language-share comparison.

This reproduces *exactly* the preparation in
`experiment/stats_ilr/scripts/prep_ilr.py` (layer 0 dropped, multiplicative zero
replacement with delta = 0.5 counts on the closed-100 count scale, the four
orthonormal pivot ILR coordinates, Aitchison mean over measured layers) for the
`arete-27b` rows of `experiment/stats_mixed/data/long.parquet`.

It additionally rebuilds the qwen3.8-27b item table from the same parquet and
compares it numerically with the canonical
`experiment/stats_ilr/data/ilr_items_qwen3.8-27b.csv`; that is the check that
justifies reusing the existing qwen3.8-27b brms fit.

Outputs (experiment/stats_modelpref/data/):
  ilr_items_arete-27b.csv   item-level Aitchison-mean ILR coordinates (2700 rows)
  ilr_items_qwen3.8-27b_rebuilt.csv   rebuilt qwen3.8-27b table (validation only)
  ilr_basis.csv             the 5 x 4 ILR basis matrix
  prep_meta.json            method parameters, row counts, validation deltas
"""
from __future__ import annotations

import json
import os

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)                       # experiment/stats_modelpref
REPO = os.path.dirname(os.path.dirname(TOP))      # repository root
LONG = os.path.join(REPO, 'experiment', 'stats_mixed', 'data', 'long.parquet')
CANON_QWEN = os.path.join(REPO, 'experiment', 'stats_ilr', 'data',
                          'ilr_items_qwen3.8-27b.csv')
OUT = os.path.join(TOP, 'data')
os.makedirs(OUT, exist_ok=True)

BANDS = ['band_en', 'band_zh', 'band_ru', 'band_other', 'band_non']
SHORT = ['en', 'zh', 'ru', 'other', 'non']
DELTA = 0.5
TOTAL = 100.0
TAGS = ['arete-27b', 'qwen3.8-27b']
ITEM_COLS = ['tag', 'lens_lang', 'prompt_lang', 'item_type', 'item_idx', 'item_key',
             'n_layers', 'z1', 'z2', 'z3', 'z4',
             'obs_en', 'obs_zh', 'obs_ru', 'obs_other', 'obs_non']


def ilr_basis() -> np.ndarray:
    """5 x 4 orthonormal pivot basis for a five-part composition."""
    d = len(SHORT)
    v = np.zeros((d, d - 1))
    for j in range(d - 1):
        r = d - j - 1
        v[j, j] = np.sqrt(r / (r + 1.0))
        v[j + 1:, j] = -np.sqrt(r / (r + 1.0)) / r
    assert np.allclose(v.sum(axis=0), 0.0, atol=1e-12)
    assert np.allclose(v.T @ v, np.eye(d - 1), atol=1e-12)
    return v


def multiplicative_replacement(x: np.ndarray, delta: float = DELTA,
                               total: float = TOTAL) -> np.ndarray:
    """Multiplicative zero replacement on the count scale, closed to `total`."""
    x = np.asarray(x, dtype=float)
    assert x.ndim == 2
    assert np.allclose(x.sum(axis=1), total), 'input rows must be closed to total'
    z = (x == 0).sum(axis=1).astype(float)
    y = np.where(x == 0, delta, x * (1.0 - z[:, None] * delta / total))
    y = y * (total / y.sum(axis=1, keepdims=True))
    return y


def build(tag: str) -> tuple[pd.DataFrame, dict]:
    df = pd.read_parquet(LONG)
    df = df[df['tag'] == tag].copy()
    n_raw = len(df)
    assert n_raw > 0, tag
    df = df[df['layer'] != 0].copy()

    x = df[BANDS].to_numpy(dtype=float)
    assert np.allclose(x.sum(axis=1), TOTAL), f'{tag}: band counts must sum to 100'
    y = multiplicative_replacement(x)
    k_zero = (x == 0).sum(axis=1)

    V = ilr_basis()
    z = np.log(y) @ V
    df[[f'z{i + 1}' for i in range(V.shape[1])]] = z
    for i, b in enumerate(SHORT):
        df[f'rep_{b}'] = y[:, i] / TOTAL

    keys = ['tag', 'lens_lang', 'prompt_lang', 'item_type', 'item_idx', 'item_key']
    zcols = [f'z{i + 1}' for i in range(V.shape[1])]
    item = (df.groupby(keys, observed=True)
              .agg(n_layers=('layer', 'nunique'),
                   **{c: (c, 'mean') for c in zcols},
                   **{f'obs_{b}': (f'band_{b}', lambda s: s.mean() / TOTAL)
                      for b in SHORT})
              .reset_index())

    # completeness / balance checks, same as prep_ilr.py
    nlay = item['n_layers']
    assert nlay.nunique() == 1, f'{tag}: layer sets differ within the tag'
    assert len(item) == 300 * 9, f'{tag}: unexpected item rows {len(item)}'

    meta = dict(
        tag=tag, raw_rows=int(n_raw), analysis_layer_rows=int(len(df)),
        item_rows=int(len(item)), n_layers=int(nlay.iloc[0]),
        dropped_layers=[0], delta_counts=DELTA, total=TOTAL,
        zero_replaced_layer_rows=int((k_zero > 0).sum()),
        zero_counts_by_band={b: int((x[:, i] == 0).sum())
                             for i, b in enumerate(BANDS)},
        item_columns=ITEM_COLS,
    )
    return item, meta


def main() -> None:
    V = ilr_basis()
    metas = []
    items = {}
    for tag in TAGS:
        item, meta = build(tag)
        items[tag] = item
        metas.append(meta)
        print(tag, '->', meta)

    # ---- write the Arete item table (deliverable) ----
    arete = items['arete-27b'][ITEM_COLS]
    arete.to_csv(os.path.join(OUT, 'ilr_items_arete-27b.csv'), index=False,
                 float_format='%.10g')
    # rebuilt qwen table kept only as provenance for the reuse check
    items['qwen3.8-27b'][ITEM_COLS].to_csv(
        os.path.join(OUT, 'ilr_items_qwen3.8-27b_rebuilt.csv'), index=False,
        float_format='%.10g')
    pd.DataFrame(V, index=SHORT, columns=[f'z{i + 1}' for i in range(4)]).to_csv(
        os.path.join(OUT, 'ilr_basis.csv'))

    # ---- validate the rebuilt qwen3.8 table against the canonical fit input ----
    can = pd.read_csv(CANON_QWEN)
    reb = items['qwen3.8-27b'][ITEM_COLS]
    assert len(can) == len(reb) == 2700
    keycols = ['tag', 'lens_lang', 'prompt_lang', 'item_type', 'item_idx', 'item_key']
    assert (can[keycols].astype(str).values == reb[keycols].astype(str).values).all(), \
        'row keys differ between canonical and rebuilt qwen3.8 tables'
    numcols = ['z1', 'z2', 'z3', 'z4', 'obs_en', 'obs_zh', 'obs_ru', 'obs_other',
               'obs_non', 'n_layers']
    deltas = {c: float(np.max(np.abs(can[c].to_numpy(float) - reb[c].to_numpy(float))))
              for c in numcols}
    print('canonical-vs-rebuilt qwen3.8 max |delta| per column:', deltas)
    assert max(deltas.values()) < 1e-8, 'rebuilt qwen3.8 table differs from canonical'
    validation = dict(
        canonical_file=CANON_QWEN,
        rebuilt_file=os.path.join(OUT, 'ilr_items_qwen3.8-27b_rebuilt.csv'),
        n_rows=int(len(can)), row_keys_identical=True,
        max_abs_delta={k: v for k, v in deltas.items()},
        conclusion=('rebuilt qwen3.8-27b item table is numerically identical to the '
                    'canonical fit input (max |delta| < 1e-8); the existing '
                    'mv_fit_qwen3.8-27b.rds fit is valid to reuse'),
    )

    meta = dict(
        source=LONG,
        method=('exact reproduction of experiment/stats_ilr/scripts/prep_ilr.py: '
                'drop layer 0; multiplicative zero replacement delta=0.5 counts '
                '(non-zeros scaled by (100-K*delta)/100, row closed to 100); four '
                'orthonormal pivot ILR coordinates [en|zh,ru,other,non]'
                '[zh|ru,other,non][ru|other,non][other|non]; arithmetic (Aitchison) '
                'mean of ILR coordinates over measured layers'),
        ilr_interpretation={
            'z1': 'log(EN) - log(geometric mean of ZH,RU,OTHER,NON)',
            'z2': 'log(ZH) - log(geometric mean of RU,OTHER,NON)',
            'z3': 'log(RU) - log(geometric mean of OTHER,NON)',
            'z4': 'log(OTHER) - log(NON)'},
        tags={m['tag']: m for m in metas},
        qwen38_reuse_validation=validation,
        package='numpy/pandas/pyarrow only',
    )
    with open(os.path.join(OUT, 'prep_meta.json'), 'w', encoding='utf-8') as fh:
        json.dump(meta, fh, indent=2)
    print('wrote', OUT)


if __name__ == '__main__':
    main()
