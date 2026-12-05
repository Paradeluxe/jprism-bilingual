# Reproducibility archive

Processed data, analysis code and CSV result summaries for

> Liu, Z., Nelyubina, M., Myachykov, A., Cambria, E., & Zhang, H. (2026).
> *Thinking Like a Bilingual: Language Models Have Preferred Languages in Their Latent Representations.*

## What is in this folder

| folder | content |
| --- | --- |
| `experiment/stats_mixed/data/` | analysis-ready composition, blackout and overlap tables |
| `experiment/stats_ilr/data/` | ILR coordinates and the model-B input tables |
| `experiment/*/scripts/`, `experiment/stats_mixed/*.py`, `experiment/stats_mixed/*.R` | analysis code for each model in the paper |
| `experiment/*/results*/` | CSV result summaries quoted in the paper and in Supplementary Tables S1–S3 |
| `experiment/manuscript_models.json` | the thirteen checkpoints, their families, depths and widths |
| `supplement/build_supplement.py` | rebuilds Supplementary Tables S1–S3 from the CSVs here |

`DATA_DICTIONARY.md` defines every column. `REPRODUCE.md` gives the software environment and the order in which the scripts are run.

## What is elsewhere in the repository

| content | location |
| --- | --- |
| corpus building, lens fitting, measurement and audit code | [`../src/`](../src) |
| the six tidy supplementary tables | [`../supplementary/tables/`](../supplementary/tables) |
| the column codebook for those tables | [`../supplementary/README.md`](../supplementary/README.md) |
| Figures 1–4 as used in the manuscript | [`../figures/`](../figures) |
| the 39 Jacobian lens tensors (about 60 GB) | <https://huggingface.co/datasets/Paradeluxe/jprism-bilingual> |

## What is not included

Raw PROBE300 measurement JSON, fitted `.rds` objects, logs and caches are not included. They are large and are not needed to rerun the reported models, because the processed tables here already contain the item-level values the models take as input.

## License

Apache License 2.0. See [`../LICENSE`](../LICENSE).
