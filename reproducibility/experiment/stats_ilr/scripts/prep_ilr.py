# -*- coding: utf-8 -*-
"""Compositional (ILR) data preparation for the JSpace five-band composition.

Stage 1 of the Miatke et al. (2026) compositional multivariate-response LMM pilot.

Input
-----
experiment/stats_mixed/data/long.parquet : one row per
    (tag, lens_lang, prompt_lang, item_key, layer) with the five top-100 band counts
    band_en, band_zh, band_ru, band_other, band_non that sum to 100 per layer.

Pipeline (exactly as specified in the task)
-------------------------------------------
1. Layer 0 is dropped, matching the current item-level analysis in
   experiment/stats_mixed/build_item_level.py (layer 0 is the embedding/output-norm
   read-out and is excluded from every published mixed model).
2. Multiplicative zero replacement on the count scale with delta = 0.5 counts
   total = 100 counts:
       K_i = number of zero bands in layer i
       replace each zero count by delta = 0.5
       scale every non-zero count by (100 - K_i * delta) / 100
       (the non-zero counts sum to 100 already, so the replaced row sums to
        100 - K_i*0.5 + K_i*0.5 = 100 exactly; closure is applied explicitly anyway)
   This is the standard multiplicative replacement of Martin-Fernandez et al. (2003)
   with delta fixed at 0.5 counts = 0.5 percentage points of the top-100 pool.
3. Four orthonormal ILR (pivot) coordinates of the five-part composition, with the
   sequential binary partition
       [ en | zh, ru, other, non ] [ zh | ru, other, non ] [ ru | other, non ] [ other | non ]
   Basis matrix V (5 x 4), columns orthonormal and zero-summing:
       v1 = sqrt(4/5) * ( 1, -1/4, -1/4, -1/4, -1/4)
       v2 = sqrt(3/4) * ( 0,  1,   -1/3, -1/3, -1/3)
       v3 = sqrt(2/3) * ( 0,  0,    1,   -1/2, -1/2)
       v4 = sqrt(1/2) * ( 0,  0,    0,    1,   -1  )
   z = clr(x) @ V  (= log(x) @ V because the columns of V sum to zero).
   Interpretation:
       z1  log(EN) - log(geometric mean of ZH,RU,OTHER,NON)   "EN prominence"
       z2  log(ZH) - log(geometric mean of RU,OTHER,NON)
       z3  log(RU) - log(geometric mean of OTHER,NON)
       z4  log(OTHER) - log(NON)                              "lettered other vs non-language"
4. Aitchison mean over the measured layers of each
   tag x lens_lang x prompt_lang x item_type x item_idx cell: the arithmetic mean of
   the four ILR coordinates equals the ILR coordinates of the Aitchison (geometric)
   mean composition, because ILR is an isometry.

Outputs (all under experiment/stats_ilr/data/)
----------------------------------------------
ilr_layers.csv.gz   layer-level replaced composition and ILR coordinates (provenance)
ilr_items.csv       item-level Aitchison-mean ILR coordinates used by the LMMs
ilr_items_qwen3-8b.csv  pilot-tag subset
ilr_basis.csv       the 5 x 4 ILR basis matrix
ilr_meta.json       exact method parameters and row counts

Run with experiment/.venv (has pyarrow):
    experiment\\.venv\\Scripts\\python.exe experiment/stats_ilr/scripts/prep_ilr.py
"""
from __future__ import annotations

import json
import os

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
ILR = os.path.dirname(HERE)                     # experiment/stats_ilr
EXP = os.path.dirname(ILR)                      # experiment
REPO = os.path.dirname(EXP)                     # repository root
LONG = os.path.join(EXP, 'stats_mixed', 'data', 'long.parquet')
OUT = os.path.join(ILR, 'data')
os.makedirs(OUT, exist_ok=True)

BANDS = ['band_en', 'band_zh', 'band_ru', 'band_other', 'band_non']
SHORT = ['en', 'zh', 'ru', 'other', 'non']
DELTA = 0.5          # counts (= percentage points of the top-100 pool)
TOTAL = 100.0
PILOT_TAG = 'qwen3-8b'


def ilr_basis() -> np.ndarray:
    """5 x 4 orthonormal pivot basis for a five-part composition."""
    d = len(SHORT)
    v = np.zeros((d, d - 1))
    for j in range(d - 1):                    # pivot part j (0-based)
        r = d - j - 1                         # number of parts to the right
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
    z = (x == 0).sum(axis=1).astype(float)                 # K_i
    y = np.where(x == 0, delta, x * (1.0 - z[:, None] * delta / total))
    y = y * (total / y.sum(axis=1, keepdims=True))         # explicit closure
    return y


def main() -> None:
    df = pd.read_parquet(LONG)
    n_raw = len(df)
    n_tags = df['tag'].nunique()
    print(f'raw rows={n_raw} tags={n_tags} layers={sorted(df.layer.unique())}')

    # ---- 1. drop layer 0 (same convention as the published item-level analysis) ----
    df = df[df['layer'] != 0].copy()

    # ---- 2. multiplicative zero replacement per layer ----
    x = df[BANDS].to_numpy(dtype=float)
    assert np.allclose(x.sum(axis=1), TOTAL), 'band counts must sum to 100'
    y = multiplicative_replacement(x)
    k_zero = (x == 0).sum(axis=1)
    print('replaced rows:', int((k_zero > 0).sum()), '/', len(df),
          '| zero-count distribution:', np.bincount(k_zero).tolist())

    # ---- 3. ILR coordinates ----
    V = ilr_basis()
    z = np.log(y) @ V
    df[[f'z{i + 1}' for i in range(V.shape[1])]] = z
    for i, b in enumerate(SHORT):
        df[f'rep_{b}'] = y[:, i] / TOTAL      # replaced share, closed to 1
    df['n_zero'] = k_zero
    df['delta'] = DELTA

    # ---- 4. Aitchison mean over layers per cell ----
    keys = ['tag', 'lens_lang', 'prompt_lang', 'item_type', 'item_idx', 'item_key']
    zcols = [f'z{i + 1}' for i in range(V.shape[1])]
    item = (df.groupby(keys, observed=True)
              .agg(n_layers=('layer', 'nunique'),
                   **{c: (c, 'mean') for c in zcols},
                   **{f'obs_{b}': (f'band_{b}', lambda s: s.mean() / TOTAL) for b in SHORT})
              .reset_index())
    # every cell must be complete (same set of measured layers for every cell)
    nlay = item['n_layers']
    per_tag = item.groupby('tag')['n_layers'].agg(['min', 'max', 'nunique'])
    print('layers per tag after dropping layer 0:\n', per_tag.to_string())
    assert per_tag['nunique'].max() == 1, 'layer sets differ within a tag'
    assert len(item) == n_tags * 300 * 9, f'unexpected item rows {len(item)}'

    # ---- outputs ----
    layer_cols = (['tag', 'lens_lang', 'prompt_lang', 'item_type', 'item_idx',
                   'item_key', 'layer', 'n_zero', 'delta']
                  + BANDS + [f'rep_{b}' for b in SHORT] + zcols)
    df[layer_cols].to_csv(os.path.join(OUT, 'ilr_layers.csv.gz'), index=False,
                          compression='gzip', float_format='%.10g')
    item.to_csv(os.path.join(OUT, 'ilr_items.csv'), index=False, float_format='%.10g')
    for tg, sub in item.groupby('tag', observed=True):
        sub.to_csv(os.path.join(OUT, f'ilr_items_{tg}.csv'), index=False,
                   float_format='%.10g')
    item[item['tag'] == PILOT_TAG].to_csv(
        os.path.join(OUT, f'ilr_items_{PILOT_TAG}.csv'), index=False, float_format='%.10g')
    pd.DataFrame(V, index=SHORT, columns=zcols).to_csv(
        os.path.join(OUT, 'ilr_basis.csv'))

    meta = dict(
        source=LONG, source_rows=n_raw, analysis_rows=len(df),
        dropped_layers=[0], layer_rule='layer 0 excluded, matching stats_mixed item-level analysis',
        n_tags=int(n_tags), n_items=int(item['item_key'].nunique()),
        n_cells_per_tag=int(len(item) / n_tags), n_layer_rows=int(len(df)),
        bands=BANDS, delta_counts=DELTA, total=TOTAL,
        zero_replacement=('multiplicative: zeros -> delta=0.5 counts; non-zeros scaled by '
                          '(100 - K*delta)/100; row closed to 100'),
        ilr='pivot/orthonormal ILR, sequential binary partition [en|zh,ru,other,non]'
            '[zh|ru,other,non][ru|other,non][other|non]',
        ilr_interpretation={f'z{i + 1}': f'{SHORT[i]} vs geometric mean of later parts'
                            for i in range(4)},
        averaging='arithmetic (Aitchison) mean of ILR coordinates over measured layers',
        rows_with_zero=int((k_zero > 0).sum()),
        zero_counts_by_band={b: int((x[:, i] == 0).sum()) for i, b in enumerate(BANDS)},
        package='numpy only (compositions/zCompositions not required)',
    )
    with open(os.path.join(OUT, 'ilr_meta.json'), 'w', encoding='utf-8') as fh:
        json.dump(meta, fh, indent=2)

    print('item rows:', len(item), '| pilot rows:',
          int((item["tag"] == PILOT_TAG).sum()))
    print('item z ranges:\n', item[zcols].describe().to_string())
    print('wrote', OUT)


if __name__ == '__main__':
    main()
