# 50_summary.R -- assemble key numbers from the post-processing CSVs into one markdown file
suppressPackageStartupMessages({library(data.table)})
args_all <- commandArgs(trailingOnly = FALSE)
this <- sub("^--file=", "", args_all[grep("^--file=", args_all)])
work <- normalizePath(file.path(dirname(this), ".."))
res_dir <- file.path(work, "results")
re <- function(f) if (file.exists(file.path(res_dir, f))) fread(file.path(res_dir, f)) else NULL

out <- c("# Key numbers: stacked beta-binomial overlap GLMM", "")

dg <- re("diagnostics_all.csv")
if (!is.null(dg)) {
  out <- c(out, "## Fit diagnostics", "",
           sprintf("- tags fitted: %d", nrow(dg)),
           sprintf("- max Rhat across all parameters/tags: %.4f", max(dg$max_rhat, na.rm = TRUE)),
           sprintf("- min bulk ESS: %d; min tail ESS: %d",
                   min(dg$min_ess_bulk, na.rm = TRUE), min(dg$min_ess_tail, na.rm = TRUE)),
           sprintf("- divergences: %d in warmup, %d after warmup; tags with any sampling divergence: %d",
                   sum(dg$divergent_warmup, na.rm = TRUE), sum(dg$divergent_sampling, na.rm = TRUE),
                   sum(dg$divergent_sampling > 0, na.rm = TRUE)),
           sprintf("- warmup treedepth mean range: %.2f-%.2f; sampling treedepth max range: %d-%d",
                   min(dg$tdmean_warmup, na.rm = TRUE), max(dg$tdmean_warmup, na.rm = TRUE),
                   min(dg$tdmax_sampling, na.rm = TRUE), max(dg$tdmax_sampling, na.rm = TRUE)),
           sprintf("- elapsed per tag: median %.1f min (range %.1f-%.1f)",
                   median(dg$elapsed_sec / 60, na.rm = TRUE),
                   min(dg$elapsed_sec / 60, na.rm = TRUE), max(dg$elapsed_sec / 60, na.rm = TRUE)),
           "")
}

mr <- re("measure_rates.csv")
if (!is.null(mr)) {
  out <- c(out, "## Model-implied marginal rates by measure (pp)", "",
           "Averaged over the 9 prompt x family cells, then over tags (equal weights).", "")
  a <- mr[, .(implied_pp = round(mean(implied_rate_pp), 2),
              observed_pp = round(mean(obs_rate_pp), 2),
              implied_min = round(min(implied_rate_pp), 2),
              implied_max = round(max(implied_rate_pp), 2)), by = measure]
  out <- c(out, "| measure | implied mean | observed mean | tag min | tag max |", "|---|---|---|---|---|",
           sprintf("| %s | %.2f | %.2f | %.2f | %.2f |", a$measure, a$implied_pp, a$observed_pp,
                   a$implied_min, a$implied_max), "")
}

pw <- re("measure_pairwise_pooled.csv")
if (!is.null(pw)) {
  out <- c(out, "## Pairwise measure differences (pp), pooled over tags", "",
           "| contrast | pooled diff | 95% CrI | P(>0) | tags positive | tags P>0.975 | tags P<0.025 |",
           "|---|---|---|---|---|---|---|",
           sprintf("| %s | %.2f | %.2f, %.2f | %.3f | %d/%d | %d | %d |",
                   pw$contrast, pw$pooled_diff_pp, pw$lo_pp, pw$hi_pp, pw$prob_gt0,
                   pw$n_tags_positive, pw$n_tags, pw$n_tags_prob_gt_0.975,
                   pw$n_tags_prob_lt_0.025), "")
}

os <- re("ordering_summary.csv")
if (!is.null(os)) {
  out <- c(out, "## Ordering of the four overlap measures", "",
           "| measure | tags ranked 1st | tags P(top)>0.5 | tags P(top)>0.95 | cells ranked 1st (of 108) | mean P(top) | mean rate (pp) |",
           "|---|---|---|---|---|---|---|",
           sprintf("| %s | %d/12 | %d | %d | %d | %.3f | %.2f |",
                   os$measure, os$n_tags_rank1, os$n_tags_prob_top_gt_0.5,
                   os$n_tags_prob_top_gt_0.95, os$n_cells_rank1, os$mean_prob_top.x,
                   os$mean_rate_pp.x), "")
}
op <- re("ordering_pairwise.csv")
if (!is.null(op)) {
  out <- c(out, "Pairwise consistency (posterior mean ranking):", "",
           "| pair | tags | cells | mean P(A>B) |", "|---|---|---|---|",
           sprintf("| %s | %d/12 | %d/%d | %.3f |", op$pair, op$n_tags_point,
                   op$n_cells_point, op$n_cells_total, op$mean_prob_cells), "")
}
rp <- re("ranking_patterns.csv")
if (!is.null(rp)) {
  pat <- rp[, .N, by = pattern][order(-N)]
  out <- c(out, "Modal ordering patterns across the 108 tag x prompt x family conditions:", "",
           "| pattern | n conditions |", "|---|---|",
           sprintf("| %s | %d |", pat$pattern, pat$N), "")
}

ph <- re("phi_by_tag.csv")
if (!is.null(ph)) {
  out <- c(out, "## Overdispersion phi by tag (beta-binomial precision, constant across measures)", "",
           "| statistic | value |", "|---|---|",
           sprintf("| tags | %d |", nrow(ph)),
           sprintf("| phi median (range) | %.1f (%.1f-%.1f) |", median(ph$phi_mean),
                   min(ph$phi_mean), max(ph$phi_mean)),
           sprintf("| implied ICC median (range) | %.4f (%.4f-%.4f) |", median(ph$icc_mean),
                   min(ph$icc_mean), max(ph$icc_mean)), "")
}

pf <- re("prompt_family_tagsummary.csv")
if (!is.null(pf)) {
  po <- pf[scope == "prompt_overall"]
  out <- c(out, "## Prompt-language effects within each measure (pp, averaged over families)", "",
           "| measure | contrast | mean effect | tags positive | tags with CrI excluding 0 |",
           "|---|---|---|---|---|",
           sprintf("| %s | %s | %.2f | %d/12 | %d/12 |", po$measure, po$contrast,
                   po$mean_effect, po$n_tags_positive, po$n_tags_sig), "")
  fo <- pf[scope == "family_overall"]
  out <- c(out, "Family effects within each measure (pp, averaged over prompts):", "",
           "| measure | contrast | mean effect | tags positive | tags with CrI excluding 0 |",
           "|---|---|---|---|---|",
           sprintf("| %s | %s | %.2f | %d/12 | %d/12 |", fo$measure, fo$contrast,
                   fo$mean_effect, fo$n_tags_positive, fo$n_tags_sig), "")
}

io <- re("interaction_omnibus.csv")
if (!is.null(io)) {
  cm <- io[measure == "cross_measure"]
  within <- io[measure != "cross_measure", .(n_tags_prob_gt_0.25 = sum(prob_gt_0.25 >= 0.95)),
               by = measure]
  out <- c(out, "## Interaction evidence (logit scale)", "",
           sprintf("- cross-measure max |interaction|: median %.2f; tags with P(max>0.25)>=0.95: %d/%d",
                   median(cm$max_abs_interaction_logit), sum(cm$prob_gt_0.25 >= 0.95), nrow(cm)))
  out <- c(out, sprintf("- within-measure prompt x family interaction, tags with P(max>0.25)>=0.95: %s",
                         paste(sprintf("%s %d/12", within$measure, within$n_tags_prob_gt_0.25),
                               collapse = "; ")), "")
}

im <- re("measure_interaction_tagsummary.csv")
if (!is.null(im)) {
  a <- im[kind == "prompt"][order(-n_tags_sig)][1:6]
  out <- c(out, "Cross-measure prompt-effect interactions (logit scale):", "",
           "| contrast | measures | mean logit | tags same sign | tags CrI excluding 0 |",
           "|---|---|---|---|---|",
           sprintf("| %s | %s vs %s | %.3f | %d/12 | %d/12 |", a$contrast,
                   a$measure_a, a$measure_b, a$mean_logit, a$n_tags_positive, a$n_tags_sig), "")
}

la <- re("lmm_agreement_summary.csv")
if (!is.null(la)) {
  out <- c(out, "## Agreement with the per-measure arcsine LMM results", "",
           "| measure | n | sign agreement | both significant | BB only | LMM only | neither | Spearman | mean |gap| pp |",
           "|---|---|---|---|---|---|---|---|---|",
           sprintf("| %s | %d | %.3f | %d | %d | %d | %d | %.3f | %.2f |",
                   la$measure, la$n, la$sign_agree_rate, la$both_sig, la$bb_only,
                   la$lmm_only, la$neither, la$spearman_pp, la$mean_abs_gap_pp), "")
}

pp <- re("ppcheck_pooled.csv")
if (!is.null(pp)) {
  out <- c(out, "## Posterior predictive check (counts, pooled over tags)", "",
           "| measure | obs mean | pred mean | obs var | pred var | obs zero frac | pred zero frac |",
           "|---|---|---|---|---|---|---|",
           sprintf("| %s | %.2f | %.2f | %.1f | %.1f | %.3f | %.3f |", pp$measure, pp$obs_mean,
                   pp$pred_mean, pp$obs_var, pp$pred_var, pp$obs_zero_frac,
                   pp$pred_zero_frac), "")
}

writeLines(out, file.path(res_dir, "summary_numbers.md"))
cat(paste(out, collapse = "\n"), "\n")
