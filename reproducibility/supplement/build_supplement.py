# -*- coding: utf-8 -*-
"""Build Supplementary Tables S1-S3 for the Nature Computational Science submission."""
import os
import sys
from pathlib import Path

import pandas as pd
from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml.ns import qn
from docx.shared import Pt, Cm

OUT = sys.argv[1]
ROOT = Path(__file__).resolve().parents[1]
ILR_DIR = ROOT / 'experiment/stats_ilr_b/results_f32_20261204'
OVERLAP_DIR = ROOT / 'experiment/stats_overlap_bb_f32_m123/results'
BLACKOUT_DIR = ROOT / 'experiment/stats_blackout_bayes_f32'
MIXED_DATA = ROOT / 'experiment/stats_mixed/data'


def signed(value):
    return f'{value:+.2f}'.replace('-', '\u2212')


def summary_range(values):
    return f'{signed(values.min())} to {signed(values.max())}'


def family_summary(frame, value, is_gemma):
    tags = frame['tag']
    mask = tags.str.startswith('gemma4') if is_gemma else ~tags.str.startswith('gemma4')
    values = frame.loc[mask, value]
    assert len(values) == (3 if is_gemma else 10), (value, is_gemma, len(values))
    return f'{signed(values.mean())} ({summary_range(values)})'


doc = Document()
style = doc.styles['Normal']
style.font.name = 'Times New Roman'
style.font.size = Pt(10)
style.paragraph_format.space_after = Pt(6)
style.paragraph_format.line_spacing = 1.15

for section in doc.sections:
    section.top_margin = Cm(2.2)
    section.bottom_margin = Cm(2.2)
    section.left_margin = Cm(2.2)
    section.right_margin = Cm(2.2)


def _no_split(table, header_rows=1):
    for i, row in enumerate(table.rows):
        trPr = row._tr.get_or_add_trPr()
        cant = trPr.makeelement(qn('w:cantSplit'), {})
        trPr.append(cant)
        if i < header_rows:
            hdr = trPr.makeelement(qn('w:tblHeader'), {})
            trPr.append(hdr)


def _keep_together(table):
    rows = table.rows
    for row in rows[:-1]:
        for cell in row.cells:
            for p in cell.paragraphs:
                p.paragraph_format.keep_with_next = True


def title(text):
    p = doc.add_paragraph()
    run = p.add_run(text)
    run.bold = True
    run.font.size = Pt(11)
    p.paragraph_format.space_before = Pt(14)
    p.paragraph_format.space_after = Pt(6)
    p.paragraph_format.keep_with_next = True
    return p


def body(text, size=10, italic=False, keep_next=False):
    p = doc.add_paragraph()
    run = p.add_run(text)
    run.font.size = Pt(size)
    run.italic = italic
    if keep_next:
        p.paragraph_format.keep_with_next = True
    return p


def table(header, rows, widths=None, size=9):
    t = doc.add_table(rows=1, cols=len(header))
    t.style = 'Table Grid'
    t.alignment = WD_TABLE_ALIGNMENT.CENTER
    hdr = t.rows[0].cells
    for i, h in enumerate(header):
        hdr[i].text = ''
        p = hdr[i].paragraphs[0]
        run = p.add_run(h)
        run.bold = True
        run.font.size = Pt(size)
        p.alignment = WD_ALIGN_PARAGRAPH.LEFT if i == 0 else WD_ALIGN_PARAGRAPH.CENTER
    for row in rows:
        cells = t.add_row().cells
        for i, val in enumerate(row):
            cells[i].text = ''
            p = cells[i].paragraphs[0]
            run = p.add_run(val)
            run.font.size = Pt(size)
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT if i == 0 else WD_ALIGN_PARAGRAPH.CENTER
    if widths:
        for row in t.rows:
            for i, w in enumerate(widths):
                row.cells[i].width = Cm(w)
    _no_split(t)
    _keep_together(t)
    return t


head = doc.add_paragraph()
r = head.add_run('Supplementary Information')
r.bold = True
r.font.size = Pt(14)
sub = doc.add_paragraph()
r = sub.add_run('Thinking Like a Bilingual: Language Models Have Preferred Languages in Their Latent Representations')
r.font.size = Pt(10.5)
r.italic = True

# ---------------------------------------------------------------- S1
title('Supplementary Table S1. Prompt-language and lens-language effects on the four ILR coordinates.')
body('Values are posterior medians of the marginal contrasts on the log-ratio coordinates z1 (English '
     'versus the other bands), z2 (Chinese versus the rest), z3 (Russian versus the rest) and z4 '
     '(other language versus non-language), with the across-model range in parentheses. The model was '
     'fitted to thirteen checkpoints: three Gemma-4 models and ten Qwen-family checkpoints (Qwen3, '
     'Qwen3.5, Qwen3.6, Qwen3.8 and the post-trained Arete-27B). ILR units are log-ratio units, so '
     'a value of +1 multiplies the ratio of the named band to the geometric mean of the others by e.',
     keep_next=True)

ilr_paths = sorted(ILR_DIR.glob('mv_contrasts_*.csv'))
assert len(ilr_paths) == 13, len(ilr_paths)
ilr = pd.concat([pd.read_csv(path) for path in ilr_paths], ignore_index=True)
assert ilr['tag'].nunique() == 13
s1_specs = [
    ('Lens ZH \u2212 EN', 'lens_main', 'zh-en', 'z1 (English)'),
    ('', 'lens_main', 'zh-en', 'z2 (Chinese)'),
    ('', 'lens_main', 'zh-en', 'z4 (other/non)'),
    ('Lens RU \u2212 EN', 'lens_main', 'ru-en', 'z1 (English)'),
    ('', 'lens_main', 'ru-en', 'z3 (Russian)'),
    ('Prompt ZH \u2212 EN', 'prompt_main', 'zh-en', 'z1 (English)'),
    ('', 'prompt_main', 'zh-en', 'z2 (Chinese)'),
    ('', 'prompt_main', 'zh-en', 'z4 (other/non)'),
    ('Prompt RU \u2212 EN', 'prompt_main', 'ru-en', 'z1 (English)'),
    ('', 'prompt_main', 'ru-en', 'z3 (Russian)'),
    ('Definitional \u2212 country\u2013capital', 'item_type_main', 'P3-P1', 'z1 (English)'),
    ('', 'item_type_main', 'P3-P1', 'z4 (other/non)'),
    ('Category\u2013clue \u2212 country\u2013capital', 'item_type_main', 'P4-P1', 'z1 (English)'),
    ('', 'item_type_main', 'P4-P1', 'z4 (other/non)'),
]
rows_s1 = []
for label, effect, contrast, coord in s1_specs:
    cell = ilr[(ilr['family'] == effect) & (ilr['contrast'] == contrast) &
               (ilr['coord'] == coord.split(' ')[0])]
    assert len(cell) == 13, (effect, contrast, coord, len(cell))
    rows_s1.append((label, coord, family_summary(cell, 'median', True),
                    family_summary(cell, 'median', False)))
table(['Contrast', 'Coordinate', 'Gemma-4 (3 models)', 'Qwen-family (10 models)'],
      rows_s1, widths=[4.6, 3.0, 4.6, 4.6])
body('The across-model range is the minimum to maximum of the model-specific posterior medians; '
     'the family value is the arithmetic mean of those model-specific medians. The Qwen-family column includes '
     'all ten Qwen-family checkpoints, including the post-trained Arete-27B. Complete interaction '
     'contrasts for every checkpoint are available in the repository supplementary tables.',
     size=9, italic=True)

# ---------------------------------------------------------------- S2
title('Supplementary Table S2. Semantic overlap between the three lenses by measure.')
body('Model-implied rates are posterior means over the nine prompt-language \u00d7 probe-family cells, '
     'weighted equally across the thirteen checkpoints. Observed rates are design-weighted raw '
     'proportions. m1 is cross-language unordered overlap, m2 cross-language ordered overlap, '
     'm3 identical-string unordered overlap and m4 ordered identical-string overlap. Rates are '
     'percentages of candidate positions.', keep_next=True)

overlap_rates = pd.read_csv(OVERLAP_DIR / 'overlap_m123_measure_rates.csv')
assert overlap_rates['tag'].nunique() == 13
assert set(overlap_rates['measure']) == {'m1', 'm2', 'm3'}
overlap_obs = pd.read_csv(MIXED_DATA / 'overlap_item.csv')
observed = {
    measure: 100 * overlap_obs[f'{measure}_stw'].sum() / overlap_obs[f'{measure}_stw_den'].sum()
    for measure in ['m1', 'm2', 'm3', 'm4']
}
measure_labels = {
    'm1': 'm1  Cross-language, unordered',
    'm2': 'm2  Cross-language, ordered',
    'm3': 'm3  Identical string, unordered',
    'm4': 'm4  Identical string, ordered',
}
rows_s2 = []
for measure in ['m1', 'm2', 'm3']:
    values = 100 * overlap_rates.loc[overlap_rates['measure'] == measure, 'mean']
    rows_s2.append((measure_labels[measure], f'{values.mean():.2f}',
                    f'{values.min():.2f} to {values.max():.2f}', f'{observed[measure]:.2f}'))
rows_s2.append((measure_labels['m4'], '\u2014', '\u2014', f'{observed["m4"]:.2f}'))
table(['Measure', 'Model-implied rate (%)', 'Across-model range', 'Observed rate (%)'],
      rows_s2, widths=[6.0, 4.0, 4.0, 3.6])

body('Pairwise differences between measures, averaged over the thirteen checkpoints, with the '
     'across-model range and the number of models with a positive difference:', size=9, italic=True,
     keep_next=True)
overlap_pairwise = pd.read_csv(OVERLAP_DIR / 'overlap_m123_pairwise.csv')
rows_s2b = []
for contrast in ['m1-m2', 'm1-m3', 'm2-m3']:
    values = 100 * overlap_pairwise.loc[overlap_pairwise['contrast'] == contrast, 'mean']
    rows_s2b.append((contrast.replace('-', ' \u2212 '), signed(values.mean()),
                     summary_range(values), f'{int((values > 0).sum())}/13'))
table(['Contrast', 'Difference (points)', 'Across-model range', 'Models positive'],
      rows_s2b, widths=[3.6, 4.0, 4.6, 3.4])
body('m4 (ordered identical-string overlap) is descriptive only: its observed rate is reported, '
     'but it is excluded from the overlap inference model and from all pairwise contrasts.', size=9, italic=True)

# ---------------------------------------------------------------- S3
title('Supplementary Table S3. Blackout: model-implied rates and single-event shares.')
body('(a) Across-checkpoint mean of the model-specific posterior-median blackout rates, as a '
     'percentage of measured layers, by lens language, prompt language and probe family. The '
     'across-model range of the model-specific posterior medians is in parentheses. The Qwen-family '
     'column contains ten checkpoints, including Arete-27B.', keep_next=True)

bayes_rates = pd.read_csv(BLACKOUT_DIR / 'bayes_marginal_rates.csv')
assert bayes_rates['tag'].nunique() == 13
s3_levels = [
    ('Lens English', 'lens_lang', 'en'),
    ('Lens Russian', 'lens_lang', 'ru'),
    ('Lens Chinese', 'lens_lang', 'zh'),
    ('Prompt English', 'prompt_lang', 'en'),
    ('Prompt Russian', 'prompt_lang', 'ru'),
    ('Prompt Chinese', 'prompt_lang', 'zh'),
    ('Country\u2013capital probes', 'item_type', 'P1'),
    ('Definitional probes', 'item_type', 'P3'),
    ('Category\u2013clue probes', 'item_type', 'P4'),
]
rows_s3a = []
for label, factor, level in s3_levels:
    cell = bayes_rates[(bayes_rates['factor'] == factor) & (bayes_rates['level'] == level)]
    assert len(cell) == 13, (factor, level, len(cell))
    values = []
    for is_gemma in [True, False]:
        mask = cell['tag'].str.startswith('gemma4') if is_gemma else ~cell['tag'].str.startswith('gemma4')
        family_values = cell.loc[mask, 'pp']
        assert len(family_values) == (3 if is_gemma else 10)
        values.append(f'{family_values.mean():.1f} ({family_values.min():.1f} to {family_values.max():.1f})')
    rows_s3a.append((label, values[0], values[1]))
table(['Factor level', 'Gemma-4 (%)', 'Qwen-family (%)'], rows_s3a, widths=[5.2, 5.2, 5.2])

body('Lens contrasts, in percentage points, averaged over prompt language and checkpoints:',
     size=9, italic=True, keep_next=True)
bayes_contrasts = pd.read_csv(BLACKOUT_DIR / 'bayes_contrasts.csv')
lens_contrasts = bayes_contrasts[bayes_contrasts['contrast_family'] == 'marginal_lens_lang']
rows_s3b = []
for contrast in ['en - zh', 'en - ru', 'zh - ru']:
    values = lens_contrasts.loc[lens_contrasts['contrast'] == contrast, 'pp_diff_median']
    assert len(values) == 13, (contrast, len(values))
    rows_s3b.append((contrast.replace(' - ', ' \u2212 '), signed(values.mean()), summary_range(values)))
table(['Contrast', 'Difference (points)', 'Across-model range'], rows_s3b, widths=[6.0, 4.4, 4.4])

single = pd.read_csv(MIXED_DATA / 'blackout_exclusive.csv')
assert single['tag'].nunique() == 13
prompt_labels = [('en', 'English'), ('zh', 'Chinese'), ('ru', 'Russian')]
lens_order = ['en', 'ru', 'zh']

body('(b) Single-blackout events by prompt language, pooled over the thirteen checkpoints. A '
     'single-blackout event is a probe and measured layer at which exactly one of the three lenses '
     'returns only fragments; the table gives the share of those events in which each lens is the '
     'dark one. These single-event results are descriptive only and do not enter the inferential tables.',
     keep_next=True)
blackout_counts = single.groupby(['prompt_lang', 'lens_lang'])['n_excl'].sum().unstack('lens_lang')
rows_s3c = []
for prompt, label in prompt_labels:
    counts = blackout_counts.loc[prompt]
    total = int(counts.sum())
    rows_s3c.append((f'{label} prompts', f'{total:,}',
                     *[f'{100 * counts[lens] / total:.1f}' for lens in lens_order]))
table(['Prompt language', 'Events', 'English dark (%)', 'Russian dark (%)', 'Chinese dark (%)'],
      rows_s3c, widths=[3.8, 3.2, 3.6, 3.6, 3.6])

body('(c) Single-survivor events by prompt language. A single-survivor event is a probe and measured '
     'layer at which exactly one lens still reads; the table gives the share of those events in which '
     'each lens is the reading one. These single-event results are descriptive only and do not enter '
     'the inferential tables.', keep_next=True)
survivor_counts = single.groupby(['prompt_lang', 'lens_lang'])['n_alive'].sum().unstack('lens_lang')
rows_s3d = []
for prompt, label in prompt_labels:
    counts = survivor_counts.loc[prompt]
    total = int(counts.sum())
    rows_s3d.append((f'{label} prompts', f'{total:,}',
                     *[f'{100 * counts[lens] / total:.1f}' for lens in ['zh', 'ru', 'en']]))
table(['Prompt language', 'Events', 'Chinese reads (%)', 'Russian reads (%)', 'English reads (%)'],
      rows_s3d, widths=[3.8, 3.2, 3.6, 3.6, 3.6])


def modal_counts(column):
    by_tag = single.groupby(['tag', 'prompt_lang', 'lens_lang'])[column].sum().unstack('lens_lang')
    by_tag = by_tag.reindex(columns=['en', 'zh', 'ru'], fill_value=0)
    # All-zero cells have no modal lens (Gemma-4-E2B has no Russian-prompt survivor events).
    has_events = by_tag.sum(axis=1) > 0
    modal = by_tag.loc[has_events].idxmax(axis=1).rename('modal').reset_index()
    return pd.crosstab(modal['prompt_lang'], modal['modal']).reindex(
        index=['en', 'zh', 'ru'], columns=['en', 'zh', 'ru'], fill_value=0)


dark_modes = modal_counts('n_excl')
survivor_modes = modal_counts('n_alive')
body('Modal lens. Across the thirteen checkpoints, the English lens was the modal dark lens in '
     f'{dark_modes.loc["en", "en"]}, {dark_modes.loc["zh", "en"]} and {dark_modes.loc["ru", "en"]} models '
     'under English, Chinese and Russian prompts, the Russian lens in '
     f'{dark_modes.loc["en", "ru"]}, {dark_modes.loc["zh", "ru"]} and {dark_modes.loc["ru", "ru"]}, and the '
     f'Chinese lens in {dark_modes.loc["en", "zh"]}, {dark_modes.loc["zh", "zh"]} and '
     f'{dark_modes.loc["ru", "zh"]}. The Chinese lens was the modal surviving lens in '
     f'{survivor_modes.loc["en", "zh"]}, {survivor_modes.loc["zh", "zh"]} and '
     f'{survivor_modes.loc["ru", "zh"]} models, and the Russian lens in '
     f'{survivor_modes.loc["en", "ru"]}, {survivor_modes.loc["zh", "ru"]} and '
     f'{survivor_modes.loc["ru", "ru"]}; the English lens was never modal. Gemma-4-E2B produced no '
     'Russian-prompt survivor events and is excluded from that modal count.', size=9, italic=True)

body('Source data: experiment/stats_ilr_b/results_f32_20261204/mv_contrasts_*.csv; '
     'experiment/stats_overlap_bb_f32_m123/results/overlap_m123_measure_rates.csv and '
     'overlap_m123_pairwise.csv; experiment/stats_blackout_bayes_f32/bayes_marginal_rates.csv and '
     'bayes_contrasts.csv; experiment/stats_mixed/data/overlap_item.csv and '
     'experiment/stats_mixed/data/blackout_exclusive.csv. The complete contrast grids for every '
     'model, prompt language, probe family and measured layer are in the repository at '
     'https://github.com/Paradeluxe/jprism-bilingual under supplementary/tables/.', size=9, italic=True)

doc.save(OUT)
print('wrote', OUT, os.path.getsize(OUT), 'bytes')
