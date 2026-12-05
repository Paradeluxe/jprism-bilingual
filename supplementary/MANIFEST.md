# Supplementary package

Inventory and folder layout for the material that accompanies the manuscript.
Regenerated 2026-12-05 after removing the obsolete Appendix Figures A1–A63.

**File count:** 9 — 6 tables, 1 document, and 2 manifest files
(`MANIFEST.md`, `MANIFEST.csv`).

## Tree

```
supplementary/
├── README.md                             # codebook: where to look, columns, filters
├── MANIFEST.md                           # this file
├── MANIFEST.csv                          # machine-readable inventory
└── tables/                               # 6 CSV files
    ├── contrast-tables.csv
    ├── cell-means.csv
    ├── omnibus-terms.csv
    ├── post-training-lens-balanced.csv
    ├── post-training-by-lens.csv
    └── recovery.csv
```

## Tables

| file | data rows | bytes | sha256 (first 16) |
| --- | ---: | ---: | --- |
| `tables/cell-means.csv` | 2,457 | 209,498 | `369e47c2afd746a2…` |
| `tables/contrast-tables.csv` | 10,647 | 1,631,817 | `351b7ace87d68177…` |
| `tables/omnibus-terms.csv` | 637 | 60,620 | `0fcda160e6c8c494…` |
| `tables/post-training-by-lens.csv` | 27 | 4,538 | `b76d9c94c60828b7…` |
| `tables/post-training-lens-balanced.csv` | 9 | 1,502 | `384e498f084adbdd…` |
| `tables/recovery.csv` | 117 | 6,248 | `b2af51db0d1af469…` |

## Where the manuscript points

| the manuscript says | file |
| --- | --- |
| "the complete contrast tables" | `tables/contrast-tables.csv` |
| "the cell means" | `tables/cell-means.csv` |
| "the omnibus terms" | `tables/omnibus-terms.csv` |
| "the post-training comparison" | `tables/post-training-lens-balanced.csv`, `tables/post-training-by-lens.csv` |
| "answer recovery" | `tables/recovery.csv` |

Supplementary Tables S1–S3 are supplied in the submission's Supplementary Information PDF.

## Provenance

The six CSV tables were regenerated on 2026-12-05 from the current analysis outputs. The three
inference tables use `experiment/stats_mixed/results/barr_*.csv` after removing the descriptive
single-event outcomes (`blackout_excl`, `blackout_alive`); m4 (`identical_ordered`) is excluded
from the overlap inference model. The post-training tables use
`experiment/stats_modelpref/f32_20261204/results/`, and recovery was rebuilt from the PROBE300
readouts. Exact source paths are recorded in `MANIFEST.csv`.

Supplementary Tables S1–S3 were regenerated the same day from
`experiment/stats_ilr_b/results_f32_20261204`, `experiment/stats_overlap_bb_f32_m123/results`,
`experiment/stats_blackout_bayes_f32`, and `experiment/stats_mixed/data/`. m4 and the
single-blackout/single-survivor results are descriptive only and do not enter the inferential
tables.
