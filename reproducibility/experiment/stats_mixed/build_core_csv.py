# -*- coding: utf-8 -*-
"""Derive data/item_level_core.csv from the item-level table.

The analysis scripts expect the arcsin-transformed shares and the rest counts; this script
only adds those columns so the parquet stays the single source of truth.
"""
import os
import sys

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))

TAGS = ['gemma4-e2b', 'gemma4-e4b', 'gemma4-12b', 'qwen3-0.6b', 'qwen3-4b', 'qwen3-8b', 'qwen3-14b', 'qwen3.5-0.8b', 'qwen3.5-2b', 'qwen3.5-9b', 'qwen3.6-27b', 'qwen3.8-27b', 'arete-27b']


def main(src='data/item_level_10.parquet', out='data/item_level_core.csv'):
    src = os.path.join(HERE, src)
    d = pd.read_parquet(src) if src.endswith('.parquet') else pd.read_csv(src)
    d = d[d.tag.isin(TAGS)].copy()
    for b in ('en', 'zh', 'ru', 'other', 'non'):
        d['arcsin_' + b] = np.arcsin(np.sqrt(np.clip(d['sh_' + b], 0, 1)))
    for x in ('en', 'zh', 'ru'):
        d['rest_A_' + x] = d['n_layers'] - d['n_boA_' + x]
        d['rest_C_' + x] = d['n_layers'] - d['n_boC_' + x]
    d['pool_topk'] = 100
    order = ['tag', 'lens_lang', 'prompt_lang', 'item_type', 'item_idx', 'item_key',
             'n_layers', 'sh_en', 'sh_zh', 'sh_ru', 'sh_other', 'sh_non',
             'bo10_en', 'bo10_zh', 'bo10_ru', 'boA_en', 'boA_zh', 'boA_ru',
             'boC_en', 'boC_zh', 'boC_ru', 'pool_blackout',
             'n_boA_en', 'n_boC_en', 'n_boA_zh', 'n_boC_zh', 'n_boA_ru', 'n_boC_ru',
             'arcsin_en', 'arcsin_zh', 'arcsin_ru', 'arcsin_other', 'arcsin_non',
             'rest_A_en', 'rest_C_en', 'rest_A_zh', 'rest_C_zh', 'rest_A_ru', 'rest_C_ru',
             'pool_topk']
    missing = [c for c in order if c not in d.columns]
    assert not missing, missing
    d = d[order]
    path = os.path.join(HERE, out)
    d.to_csv(path, index=False)
    print('rows: %d  tags: %d  cells/tag: %d  layers: %s' % (
        len(d), d.tag.nunique(),
        d.groupby('tag').apply(lambda x: x.groupby(['lens_lang', 'prompt_lang']).ngroups,
                               include_groups=False).max(),
        sorted(d.groupby('tag').n_layers.unique().apply(lambda v: int(np.median(v))))))
    print('wrote', path)


if __name__ == '__main__':
    main(*sys.argv[1:])
