# Reproducing the analyses

Run every command from this directory, so that the relative paths the scripts use resolve to the `experiment/` mirror here.

## Software

- Python 3.12 with NumPy, pandas and PyArrow.
- R 4.4.1.
- R packages: brms 2.23.0, rstan 2.32.7, lme4 2.0-1, lmerTest 3.2-1, emmeans 1.10-1, posterior and bayesplot.
- Rtools 4.5, which supplies the Stan toolchain on Windows.

Scripts contain two absolute Windows paths, `R_HOME` and the Rtools paths. Change them to your own R and Rtools installation before running. Everything else is resolved relative to the script location or to this directory.

`cmdstan` is not needed: brms compiles the Stan model with rstan.

## What can be rerun here

Every statistical model reported in the paper can be refitted from the tables in this folder:

- composition model B, from `experiment/stats_ilr/data/ilr_items_*.csv`
- the stacked overlap beta-binomial model, from `experiment/stats_mixed/data/overlap_item.csv`
- the Bayesian binomial blackout model, from `experiment/stats_mixed/data/item_level_core.csv`
- the arcsine LMMs, from `item_level_core.csv`, `blackout_exclusive.csv` and `overlap_long_stw.csv`
- the Arete-27B versus Qwen3.8-27B comparison, from `long.parquet`
- Supplementary Tables S1–S3, from the CSV results

## What cannot be rerun here

The derivation of the processed tables from the raw PROBE300 measurement JSON is not included. `experiment/stats_mixed/build_dataset.py`, `build_core_csv.py`, `build_overlap_long.py` and `build_blackout_exclusive.py` are the scripts that produce them, and they read the raw JSON tree, which is about 1.8 GB and is not part of this archive. The processed tables they produce are included, so the models themselves remain fully reproducible.

Likewise, lens fitting and probe measurement are part of the `src/` tree and need the model checkpoints and the lens tensors.

## Order of operations

1. Composition model B, twelve main checkpoints then Arete-27B:

   ```bash
   python experiment/stats_ilr_b/scripts/run_fits_f32_20261204.py --max-parallel 3
   Rscript experiment/stats_ilr_b/scripts/analyze_mvb.R
   python experiment/stats_ilr_b/scripts/summarise_b.py
   Rscript experiment/stats_ilr_b/scripts/compose_aitchison_f32.R
   ```

2. Stacked overlap beta-binomial model:

   ```bash
   Rscript experiment/stats_overlap_bb_f32_m123/scripts/20_batch_fit.R
   Rscript experiment/stats_overlap_bb_f32_m123/scripts/30_postprocess.R
   Rscript experiment/stats_overlap_bb_f32_m123/scripts/50_summary.R
   Rscript experiment/stats_overlap_bb_f32_m123/scripts/pairwise_m123.R
   Rscript experiment/stats_overlap_bb_f32_m123/scripts/70_report_numbers.R
   ```

3. Bayesian binomial blackout model, one worker per checkpoint:

   ```bash
   Rscript experiment/stats_blackout_bayes_f32/run_tag_worker.R <tag>
   Rscript experiment/stats_blackout_bayes_f32/merge_bayes_outputs.R
   Rscript experiment/stats_blackout_bayes_f32/extract_bayes_numbers.R
   Rscript experiment/stats_blackout_bayes_f32/make_report_tables.R
   ```

4. Arcsine LMMs and the blackout LMM:

   ```bash
   Rscript experiment/stats_mixed/run_barr_selection.R
   Rscript experiment/stats_mixed/run_barr_results.R
   python experiment/stats_mixed/run_pool_bo_lmm.py
   ```

5. Arete-27B versus Qwen3.8-27B:

   ```bash
   python experiment/stats_modelpref/scripts/01_prep_arete.py
   Rscript experiment/stats_modelpref/scripts/02_fit_brms_mv.R
   Rscript experiment/stats_modelpref/scripts/03b_compose_compare_modelB.R
   python experiment/stats_modelpref/scripts/04_make_tables.py
   Rscript experiment/stats_modelpref/scripts/05_fit_diagnostics.R
   ```

6. Supplementary Tables S1–S3:

   ```bash
   python supplement/build_supplement.py Supplementary_Tables_S1-S3.docx
   ```

## Seeds and settings

The sampling settings are in the scripts: four chains, 2,000 iterations with 1,000 warm-up, adapt-delta 0.95, seed 20261124. The scripts print the convergence diagnostics, which match the values reported in the manuscript.

## Figures

Figures 1–4 are in `../figures`. The plotting code is in `../tools/fig-test`, and it reads the same processed tables, plus `experiment/manuscript_models.json`, which is included here for that purpose.
