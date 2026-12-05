# -*- coding: utf-8 -*-
"""Summarise model-B sampler/convergence diagnostics and compare them with model A.

Reads the per-tag files written by scripts/fit_b.R (mvb_fitinfo_<tag>.txt,
mvb_recheck_<tag>.txt), scripts/analyze_b.R (mvb_diag_<tag>.csv) and the model-A
diagnostics (experiment/stats_ilr/results/mv_diag_<tag>.csv, or
results/modelA_arete/mva_diag_arete-27b.csv for Arete), plus the Arete A fitinfo.

Writes into experiment/stats_ilr_b/results/:
  b_convergence.csv     per-tag all-parameter + fixed-effect convergence of model B
  b_worst_params.csv    top-10 worst-Rhat parameters of model B per tag
  ab_convergence.csv    side-by-side A vs B convergence (max all-param Rhat etc.)
"""

from __future__ import annotations

import os
import re
import sys
import numpy as np
import pandas as pd
HERE = os.path.dirname(os.path.abspath(__file__))
ILR_B = os.path.dirname(HERE)                    # experiment/stats_ilr_b
ROOT = os.path.dirname(os.path.dirname(ILR_B))   # repository root
RES = os.path.join(ILR_B, 'results')
ILR_A_RES = os.path.join(ROOT, 'experiment', 'stats_ilr', 'results')
MPREF_RES = os.path.join(ROOT, 'experiment', 'stats_modelpref', 'results')
RES_A_ARETE = os.path.join(RES, 'modelA_arete')

TAGS = [
    'gemma4-12b', 'gemma4-e2b', 'gemma4-e4b',
    'qwen3-0.6b', 'qwen3-4b', 'qwen3-8b', 'qwen3-14b',
    'qwen3.5-0.8b', 'qwen3.5-2b', 'qwen3.5-9b',
    'qwen3.6-27b', 'qwen3.8-27b', 'arete-27b',
]


def parse_kv(path: str) -> dict:
    out = {}
    if not os.path.exists(path):
        return out
    for line in open(path, encoding='utf-8', errors='replace'):
        line = line.strip()
        if not line or ':' not in line:
            continue
        k, v = line.split(':', 1)
        out[k.strip()] = v.strip()
    return out


def fnum(d: dict, key: str) -> float:
    try:
        return float(d.get(key, 'nan'))
    except (TypeError, ValueError):
        return np.nan


def main() -> int:
    rows = []
    worst_rows = []
    for tag in TAGS:
        info_p = os.path.join(RES, f'mvb_fitinfo_{tag}.txt')
        if not os.path.exists(info_p):
            continue
        info = parse_kv(info_p)
        rech = parse_kv(os.path.join(RES, f'mvb_recheck_{tag}.txt'))
        diag = {}
        dp = os.path.join(RES, f'mvb_diag_{tag}.csv')
        if os.path.exists(dp):
            d = pd.read_csv(dp)
            diag = dict(zip(d['metric'].astype(str), d['value']))

        cor = info.get('cor_params', rech.get('cor_params', ''))
        sd = info.get('sd_params', rech.get('sd_params', ''))
        worst = info.get('worst_rhat_params') or rech.get('top10_worst_rhat', '')
        row = {
            'tag': tag,
            'fit_secs': fnum(info, 'fit_wall_secs'),
            'n_params': fnum(info, 'n_params_rhat'),
            'n_sd_params': 0 if not sd or sd == 'NONE' else len(sd.split('|')),
            'n_cor_params': 0 if not cor or cor == 'NONE' else len(cor.split('|')),
            'n_rescor_params': len(info.get('rescor_params', '').split('|'))
                               if info.get('rescor_params') else np.nan,
            'max_rhat_all': fnum(info, 'max_rhat'),
            'max_rhat_fixed': fnum(info, 'max_rhat_fixed'),
            'min_bulk_ess_fixed': fnum(info, 'min_bulk_ess_fixed'),
            'min_tail_ess_fixed': fnum(info, 'min_tail_ess_fixed'),
            'min_neff_ratio_all': fnum(info, 'min_neff_ratio'),
            'divergences': fnum(info, 'divergent'),
            'max_treedepth': fnum(info, 'max_treedepth'),
            'frac_draws_at_max_treedepth': diag.get('frac_draws_at_max_treedepth', np.nan),
            'worst_rhat_params': worst,
        }
        rows.append(row)
        if worst and worst != 'NA':
            # parameter names may contain commas inside brackets, e.g.
            # r_probe__z2[P1#90,Intercept]=1.0041
            pat = re.compile(r'((?:[^,\[\]]|\[[^\]]*\])+)=([0-9.]+)')
            for rank, m in enumerate(pat.finditer(worst), start=1):
                worst_rows.append({'tag': tag, 'rank': rank,
                                   'parameter': m.group(1).strip(),
                                   'rhat': float(m.group(2))})

    b = pd.DataFrame(rows).sort_values('tag')
    b.to_csv(os.path.join(RES, 'b_convergence.csv'), index=False)
    if worst_rows:
        pd.DataFrame(worst_rows).to_csv(os.path.join(RES, 'b_worst_params.csv'), index=False)

    # ---- side-by-side with model A ----
    ab_rows = []
    b_tags = set(b['tag'])
    for tag in TAGS:
        if tag not in b_tags:
            continue
        a_diag_p = (os.path.join(RES_A_ARETE, 'mva_diag_arete-27b.csv')
                    if tag == 'arete-27b'
                    else os.path.join(ILR_A_RES, f'mv_diag_{tag}.csv'))
        a_info_p = (os.path.join(MPREF_RES, 'mv_fitinfo_arete-27b.txt')
                    if tag == 'arete-27b' else '')
        a = {}
        if os.path.exists(a_diag_p):
            d = pd.read_csv(a_diag_p)
            a = dict(zip(d['metric'].astype(str), d['value']))
        ainfo = parse_kv(a_info_p) if a_info_p else {}
        brow = b[b['tag'] == tag].iloc[0]
        ab_rows.append({
            'tag': tag,
            'a_max_rhat_all': float(a.get('max_rhat_all_params', ainfo.get('max_rhat', np.nan))),
            'b_max_rhat_all': brow['max_rhat_all'],
            'a_min_neff_ratio': float(a.get('min_neff_ratio_all_params',
                                            ainfo.get('min_neff_ratio', np.nan))),
            'b_min_neff_ratio': brow['min_neff_ratio_all'],
            'a_divergences': float(a.get('divergences', ainfo.get('divergent', np.nan))),
            'b_divergences': brow['divergences'],
            'a_max_treedepth': float(a.get('max_treedepth', ainfo.get('max_treedepth', np.nan))),
            'b_max_treedepth': brow['max_treedepth'],
            'a_fit_secs': float(ainfo.get('fit_wall_secs', np.nan)),
            'b_fit_secs': brow['fit_secs'],
            'a_n_params': float(a.get('n_params_rhat', ainfo.get('n_params_rhat', np.nan))),
            'b_n_params': brow['n_params'],
        })
    ab = pd.DataFrame(ab_rows).sort_values('tag')
    ab.to_csv(os.path.join(RES, 'ab_convergence.csv'), index=False)
    print(b.to_string(index=False))
    print()
    print(ab.to_string(index=False))
    return 0


if __name__ == '__main__':
    sys.exit(main())
