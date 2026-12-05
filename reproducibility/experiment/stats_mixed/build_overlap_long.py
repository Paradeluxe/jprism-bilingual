# -*- coding: utf-8 -*-
"""Stack the four overlap measures into one long dataset for the semantic-type model.

One row per model x prompt x probe x semantic type, with the arcsine-transformed
content-word rate. Output: experiment/stats_mixed/data/overlap_long_stw.csv
"""
import os

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, 'data')
CORE = ['gemma4-e2b', 'gemma4-e4b', 'gemma4-12b', 'qwen3-0.6b', 'qwen3-4b',
        'qwen3-8b', 'qwen3-14b', 'qwen3.5-0.8b', 'qwen3.5-2b', 'qwen3.5-9b', 'qwen3.6-27b', 'qwen3.8-27b', 'arete-27b']
MEASURES = [('m1', 'cross'), ('m2', 'cross_ordered'),
            ('m3', 'identical'), ('m4', 'identical_ordered')]


def main():
    d = pd.read_csv(os.path.join(DATA, 'overlap_item.csv'))
    d = d[d.tag.isin(CORE)].copy()
    d['probe'] = d.item_type.astype(str) + '_' + d.item_idx.astype(str)
    rows = []
    for meas, label in MEASURES:
        e = d[['tag', 'prompt_lang', 'item_type', 'probe',
               '%s_stw_rate' % meas]].copy()
        e.columns = ['tag', 'prompt', 'family', 'probe', 'rate']
        e['sem_type'] = label
        rows.append(e)
    long = pd.concat(rows, ignore_index=True)
    long['ang'] = np.arcsin(np.sqrt(long['rate'].clip(0, 1)))
    out = os.path.join(DATA, 'overlap_long_stw.csv')
    long.to_csv(out, index=False)
    print('wrote', out, long.shape)


if __name__ == '__main__':
    main()
