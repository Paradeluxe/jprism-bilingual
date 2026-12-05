# Data dictionary

All files live under `experiment/`. Counts are for the released files.

## `stats_mixed/data/long.parquet`

723,600 rows, 28 columns. One row per checkpoint × lens × prompt language × probe × measured layer.

| column | meaning |
| --- | --- |
| `tag` | checkpoint tag, one of the thirteen analysed models |
| `model_key`, `family` | model identifier and model family |
| `lens_lang` | language of the fitting corpus of the lens: `en`, `zh`, `ru` |
| `prompt_lang` | language of the probe prompt: `en`, `zh`, `ru` |
| `item_type` | probe family: `P1` country–capital, `P3` definitional, `P4` category–clue |
| `item_idx`, `item_key` | probe index within its family and the probe identifier |
| `layer` | measured layer index, layer 0 excluded |
| `n_layers_total`, `rel_depth` | transformer depth and named relative depth of the layer |
| `band_en`, `band_zh`, `band_ru` | number of top-100 slots carrying that language |
| `band_other` | top-100 slots carrying a natural language that is not EN, ZH or RU. It equals `band_x + band_n_letters` |
| `band_x` | hub-marked foreign-Latin words, a sub-count of `band_other` |
| `band_n_letters` | letter-bearing tokens in other scripts, a sub-count of `band_other` |
| `band_non` | non-language slots. The five bands EN, ZH, RU, other and non sum to 100 in every row, and `band_x` and `band_n_letters` are reported alongside because they partition `band_other` |
| `j_rank` | rank of the answer family in the lens readout |
| `hit10` | whether the answer family appears in the top 10 |
| `blackout` | pool-blackout flag for this layer: no letter-bearing token in the top 10 and non-language share of at least 0.50 |
| `pool_non_lang_share` | non-language share of the top-100 pool |
| `pool_size` | candidate depth, 100 |
| `version`, `lens_storage`, `lens_recipe`, `lens_family` | lens provenance fields |
| `raw_file` | source measurement file |

## `stats_mixed/data/item_level_core.csv`

35,100 rows, 40 columns. One row per checkpoint × lens × prompt language × probe, averaged over measured layers. This is the input for the arcsine LMMs and the Bayesian binomial model.

| column | meaning |
| --- | --- |
| `tag`, `lens_lang`, `prompt_lang`, `item_type`, `item_idx`, `item_key` | as in `long.parquet` |
| `n_layers` | number of measured layers for that checkpoint |
| `sh_en`, `sh_zh`, `sh_ru`, `sh_other`, `sh_non` | mean band share over measured layers, in [0, 1] |
| `bo10_*` | proportion of measured layers on which that language's token does not appear in the top 10, with no share condition |
| `boA_*` | proportion of layers on which that language's token is absent from the top 10 and its top-100 share is below 0.50 |
| `boC_*` | proportion of layers on which that language's band is empty |
| `pool_blackout` | proportion of layers meeting the pool-blackout criterion: no letter-bearing token in the top 10 and non-language share of at least 0.50 |
| `n_boA_*`, `n_boC_*` | layer counts behind `boA` and `boC` |
| `arcsin_*` | arcsine square-root transform of `sh_*` |
| `rest_A_*`, `rest_C_*` | `n_layers` minus the corresponding layer count |
| `pool_topk` | candidate depth, 100 |

## `stats_mixed/data/blackout_exclusive.csv`

35,100 rows, 14 columns. One row per checkpoint × lens × prompt language × probe. Holds the single-blackout and single-survivor counts behind Figure 4 and Supplementary Table S3.

| column | meaning |
| --- | --- |
| `tag`, `lens_lang`, `prompt_lang`, `item_type`, `item_idx`, `item_key` | cell identifiers |
| `n_layers` | measured layers |
| `n_excl`, `n_alive` | layers on which this lens alone is dark, and on which it alone reads |
| `n_blackout` | layers on which this lens is dark |
| `mean_nb` | mean number of dark lenses over layers |
| `rate`, `rate_alive`, `blackout_rate` | the three counts above divided by `n_layers` |

## `stats_mixed/data/overlap_item.csv`

11,700 rows, 31 columns. One row per checkpoint × prompt language × probe. Overlap is computed across the three lenses, so there is no lens column.

| column | meaning |
| --- | --- |
| `tag`, `prompt_lang`, `item_type`, `item_idx` | cell identifiers |
| `n_layers` | measured layers |
| `m1_stw`, `m1_all` | cross-language unordered overlap, stopwords excluded and included |
| `m2_stw`, `m2_all` | cross-language ordered overlap |
| `m3_stw`, `m3_all` | identical-string unordered overlap |
| `m4_stw`, `m4_all` | identical-string ordered overlap |
| `*_den`, `*_rate` | denominator and rate for each measure |
| `content_pos` | number of content-word positions |
| `content_density` | `content_pos` divided by `n_layers × 3 × 100` |

The `_stw` columns are the primary measure because stopwords keep their positions but are excluded from matching. The `_all` columns include stopwords and are reported for comparison.

## `stats_mixed/data/overlap_long_stw.csv`

35,100 rows, 7 columns. Long form of the overlap table used by the arcsine sensitivity models.

| column | meaning |
| --- | --- |
| `tag`, `prompt`, `family`, `probe` | cell identifiers |
| `sem_type` | `cross`, `cross_ordered`, `identical`, `identical_ordered` |
| `rate` | overlap rate |
| `ang` | arcsine square-root transform of `rate` |

## `stats_ilr/data/ilr_items_<tag>.csv`

2,700 rows, 16 columns per checkpoint. Layer-averaged isometric log-ratio coordinates, the response of composition model B.

| column | meaning |
| --- | --- |
| `tag`, `lens_lang`, `prompt_lang`, `item_type`, `item_idx`, `item_key` | cell identifiers |
| `n_layers` | measured layers |
| `z1`–`z4` | the four orthonormal ILR coordinates |
| `obs_en`, `obs_zh`, `obs_ru`, `obs_other`, `obs_non` | observed band shares before transformation |

`ilr_basis.csv` holds the 5 × 4 orthonormal basis. `ilr_meta.json` records the zero-replacement constant, the dropped layer and the row counts.

## Result summaries

| folder | content |
| --- | --- |
| `stats_ilr_b/results_f32_20261204/` | per-checkpoint fixed effects, cell means, contrasts, joint tests, share effects, diagnostics, and the back-transformed Aitchison composition |
| `stats_overlap_bb_f32_m123/results/` | per-checkpoint fixed effects, variance components, posterior predictive checks, and the merged measure rates, cells and pairwise contrasts |
| `stats_blackout_bayes_f32/` | merged marginal rates, contrasts, cell draws, fixed and random effects, diagnostics and status |
| `stats_modelpref/f32_20261204/results/` | the Arete-27B minus Qwen3.8-27B comparison, model level and by lens |
| `stats_mixed/results/` | `barr_*.csv` for the arcsine LMMs and `pool_bo_lmm_*.csv` for the blackout LMM |
