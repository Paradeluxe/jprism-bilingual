# -*- coding: utf-8 -*-
"""Format the two-model comparison CSVs into markdown tables for REPORT.md."""
import os

import pandas as pd

REPO = r'E:\hermes_playground\jspace-repo'
R = os.path.join(REPO, 'experiment', 'stats_modelpref', 'results')
B = ['en', 'zh', 'ru', 'other', 'non']
Z = ['z1', 'z2', 'z3', 'z4']
LENS = ['en', 'zh', 'ru']
MODEL_NAME = {'qwen3.8-27b': 'Qwen3.8-27B', 'arete-27b': 'Arete-27B'}


def ci2(d, lo, hi):
    return f'{d:+.2f} [{lo:+.2f}, {hi:+.2f}]'


def ci3(d, lo, hi):
    return f'{d:+.3f} [{lo:+.3f}, {hi:+.3f}]'


def ci_for(scale, d, lo, hi):
    return ci2(d, lo, hi) if scale == 'band_pp' else ci3(d, lo, hi)


def md_table(headers, rows):
    out = ['| ' + ' | '.join(headers) + ' |',
           '|' + '|'.join([' --- ' for _ in headers]) + '|']
    for r in rows:
        out.append('| ' + ' | '.join(str(x) for x in r) + ' |')
    return '\n'.join(out)


def table_comp():
    c = pd.read_csv(os.path.join(R, 'composition_modellevel.csv'))
    rows = []
    for comp in B:
        v = {}
        for m in ['qwen3.8-27b', 'arete-27b']:
            q = c[(c.model == m) & (c.scale == 'band_pct') & (c.component == comp)].iloc[0]
            v[m] = f'{q["median"]:.2f} [{q["l95"]:.2f}, {q["u95"]:.2f}]'
        rows.append((comp, v['qwen3.8-27b'], v['arete-27b']))
    for comp in Z:
        v = {}
        for m in ['qwen3.8-27b', 'arete-27b']:
            q = c[(c.model == m) & (c.scale == 'ilr') & (c.component == comp)].iloc[0]
            v[m] = f'{q["median"]:.3f} [{q["l95"]:.3f}, {q["u95"]:.3f}]'
        rows.append((comp, v['qwen3.8-27b'], v['arete-27b']))
    return rows


def table_diff():
    d = pd.read_csv(os.path.join(R, 'diff_modellevel.csv'))
    rows = []
    for scale, comps in [('band_pp', B), ('ilr', Z)]:
        for comp in comps:
            q = d[(d.scale == scale) & (d.component == comp)].iloc[0]
            exclude = 'yes' if (q.l95 > 0 or q.u95 < 0) else 'no'
            rows.append((comp, scale.replace('_pp', ' (pp)'),
                         ci_for(scale, q['median'], q.l95, q.u95),
                         f'{q.pd:.3f}', exclude))
    return rows


def table_lens():
    d = pd.read_csv(os.path.join(R, 'diff_by_lens.csv'))
    rows = []
    for scale, comps in [('band_pp', B), ('ilr', Z)]:
        for comp in comps:
            vals = []
            for L in LENS:
                q = d[(d.scale == scale) & (d.component == comp) &
                      (d.lens_lang == L)].iloc[0]
                vals.append(ci_for(scale, q['median'], q.l95, q.u95))
            rows.append((comp, scale.replace('_pp', ' (pp)'), *vals))
    return rows


def table_lens_pd():
    d = pd.read_csv(os.path.join(R, 'diff_by_lens.csv'))
    rows = []
    for scale, comps in [('band_pp', B), ('ilr', Z)]:
        for comp in comps:
            vals = []
            for L in LENS:
                q = d[(d.scale == scale) & (d.component == comp) &
                      (d.lens_lang == L)].iloc[0]
                vals.append(f'{q.pd:.3f}')
            rows.append((comp, scale.replace('_pp', ' (pp)'), *vals))
    return rows


def table_comp_by_lens():
    c = pd.read_csv(os.path.join(R, 'composition_by_lens.csv'))
    rows = []
    for m in ['qwen3.8-27b', 'arete-27b']:
        for L in LENS:
            sub = c[(c.model == m) & (c.scale == 'band_pct') & (c.lens_lang == L)]
            vals = []
            for band in B:
                q = sub[sub.component == band].iloc[0]
                vals.append(f'{q["median"]:.1f}')
            rows.append((MODEL_NAME[m], L, *vals))
    return rows


def table_mxl():
    d = pd.read_csv(os.path.join(R, 'model_x_lens.csv'))
    rows = []
    for scale, comps in [('band_pp', B), ('ilr', Z)]:
        for comp in comps:
            vals = []
            for ctr in ['lens_zh_minus_lens_en', 'lens_ru_minus_lens_en']:
                q = d[(d.scale == scale) & (d.component == comp) &
                      (d.contrast == ctr)].iloc[0]
                vals.append(ci_for(scale, q['median'], q.l95, q.u95))
            rows.append((comp, scale.replace('_pp', ' (pp)'), *vals))
    return rows


def table_stab():
    d = pd.read_csv(os.path.join(R, 'lens_stability.csv'))
    rows = []
    for scale, comps in [('band_pp', B), ('ilr', Z)]:
        for comp in comps:
            q = d[(d.scale == scale) & (d.component == comp)].iloc[0]
            fmt = (lambda x: f'{x:+.2f}') if scale == 'band_pp' else (lambda x: f'{x:+.3f}')
            rows.append((comp, scale.replace('_pp', ' (pp)'),
                         fmt(q.balanced_median), fmt(q.lens_en_median),
                         fmt(q.lens_zh_median), fmt(q.lens_ru_median),
                         int(q.n_lens_same_sign_as_balanced),
                         'yes' if q.all_lens_same_sign_as_balanced else 'no',
                         f'{q.p_all_three_lens_same_sign:.3f}'))
    return rows


def table_lens_prompt(comp):
    d = pd.read_csv(os.path.join(R, 'diff_by_lens_prompt.csv'))
    d = d[(d.scale == 'band_pp') & (d.component == comp)]
    rows = []
    for L in LENS:
        vals = []
        for P in ['en', 'zh', 'ru']:
            q = d[(d.lens_lang == L) & (d.prompt_lang == P)].iloc[0]
            vals.append(f'{q["median"]:+.2f} [{q.l95:+.2f}, {q.u95:+.2f}]')
        rows.append((L, *vals))
    return rows


if __name__ == '__main__':
    print('## composition (posterior median [95% CrI])')
    print(md_table(['component', 'Qwen3.8-27B', 'Arete-27B'], table_comp()))
    print('\n## model-level difference (Arete - Qwen3.8)')
    print(md_table(['component', 'scale', 'median [95% CrI]', 'pd', 'CrI excludes 0'],
                   table_diff()))
    print('\n## composition by lens (Aitchison band %, posterior median)')
    print(md_table(['model', 'lens'] + B, table_comp_by_lens()))
    print('\n## within-lens model difference')
    print(md_table(['component', 'scale', 'lens EN', 'lens ZH', 'lens RU'],
                   table_lens()))
    print('\n## within-lens posterior probability of direction')
    print(md_table(['component', 'scale', 'EN', 'ZH', 'RU'], table_lens_pd()))
    print('\n## model x lens contrasts (difference of model differences)')
    print(md_table(['component', 'scale', 'ZH-EN', 'RU-EN'], table_mxl()))
    print('\n## lens stability')
    print(md_table(['component', 'scale', 'balanced', 'lens EN', 'lens ZH',
                    'lens RU', 'n same', 'all3', 'P(all3 same sign)'],
                   table_stab()))
    print('\n## EN band difference by lens x prompt (pp)')
    print(md_table(['lens', 'prompt EN', 'prompt ZH', 'prompt RU'],
                   table_lens_prompt('en')))
    print('\n## NON band difference by lens x prompt (pp)')
    print(md_table(['lens', 'prompt EN', 'prompt ZH', 'prompt RU'],
                   table_lens_prompt('non')))
    print('\n## observed arithmetic composition')
    a = pd.read_csv(os.path.join(R, 'observed_arithmetic.csv'))
    rows = []
    for _, q in a.iterrows():
        rows.append((q.band, f'{q.arete_mean_pct:.2f}', f'{q.qwen38_mean_pct:.2f}',
                     f'{q.diff_pp:+.2f} [{q.diff_boot_l95:+.2f}, '
                     f'{q.diff_boot_u95:+.2f}]', f'{q.boot_pd:.3f}'))
    print(md_table(['band', 'Arete mean %', 'Qwen3.8 mean %',
                    'difference pp [probe-bootstrap 95% CI]', 'bootstrap pd'], rows))
