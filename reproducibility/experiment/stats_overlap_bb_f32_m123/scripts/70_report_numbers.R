# 70_report_numbers.R -- compact numeric extract for REPORT.md
suppressPackageStartupMessages({library(data.table)})
args_all <- commandArgs(trailingOnly = FALSE)
this <- sub("^--file=", "", args_all[grep("^--file=", args_all)])
work <- normalizePath(file.path(dirname(this), ".."))
repo <- normalizePath(file.path(work, "..", ".."))
res <- file.path(work, "results")
re <- function(f) fread(file.path(res, f))

cat("=== measure rates pooled across tags (mean of tag-level implied rates)\n")
mr <- re("measure_rates.csv")
print(mr[, .(tags = .N, implied_mean = round(mean(implied_rate_pp), 2),
             implied_min = round(min(implied_rate_pp), 2),
             implied_max = round(max(implied_rate_pp), 2),
             observed_mean = round(mean(obs_rate_pp), 2)), by = measure])

cat("\n=== measure omnibus (range across 4 measures, pp) per tag\n")
print(re("measure_omnibus.csv")[, .(tag, range_pp, range_lo, range_hi,
                                    prob_range_gt_5pp)])

cat("\n=== ordering per tag: top measure and m2 vs m3\n")
ob <- re("ordering_by_tag.csv")
print(dcast(ob, tag ~ measure, value.var = "rate_pp"))
op <- re("ordering_pairwise.csv")
print(op)

cat("\n=== m2 vs m3 per tag (posterior P(m2>m3) and point order)\n")
oj <- fread(file.path(res, "lmm_vs_bb_prompt.csv"))
cat("(see ordering_by_tag for ranks)\n")
print(ob[measure %in% c("m2", "m3"), .(tag, measure, rate_pp, rank_point, prob_top)])

cat("\n=== LMM (arcsine) prompt contrast directions and significance, 12 tags\n")
lmm <- fread(file.path(repo, "experiment", "stats_mixed", "results", "overlap_lmm_pair.csv"))
lmm[, contrast := gsub(" ", "", contrast)]
ag <- lmm[, .(n = .N, n_sig = sum(p < .05),
              n_pos = sum(estimate > 0), n_neg = sum(estimate < 0),
              mean_est = round(mean(estimate), 4)),
          by = .(dv, contrast)]
print(ag[order(dv, contrast)])

cat("\n=== BB prompt contrast directions and significance, 12 tags\n")
bb <- fread(file.path(res, "lmm_vs_bb_prompt.csv"))
bb[, contrast := gsub(" ", "", contrast)]
ag2 <- bb[, .(n = .N, n_sig = sum(bb_sig),
               n_pos = sum(bb_diff_pp > 0), n_neg = sum(bb_diff_pp < 0),
               mean_pp = round(mean(bb_diff_pp), 2)),
          by = .(measure, contrast)]
print(ag2[order(measure, contrast)])

cat("\n=== sign agreement by measure x contrast\n")
print(bb[, .(n = .N, agree = sum(sign_agree), frac = round(mean(sign_agree), 3)),
         by = .(measure, contrast)][order(measure, contrast)])

cat("\n=== per-tag measure rates (implied, pp)\n")
print(dcast(mr, tag ~ measure, value.var = "implied_rate_pp"))

cat("\n=== phi per tag\n")
print(re("phi_by_tag.csv")[, .(tag, phi_mean, phi_lo, phi_hi)])

cat("\n=== tag summary: prompt effects (pooled mean over tags, pp)\n")
pf <- re("prompt_family_tagsummary.csv")
print(pf[scope == "prompt_overall", .(measure, contrast, mean_effect, n_tags_positive, n_tags_sig)])
print(pf[scope == "family_overall", .(measure, contrast, mean_effect, n_tags_positive, n_tags_sig)])

cat("\n=== cross-measure prompt interaction summary (top rows)\n")
im <- re("measure_interaction_tagsummary.csv")
print(im[kind == "prompt"][order(-n_tags_sig)][1:10])

cat("\n=== interaction omnibus\n")
io <- re("interaction_omnibus.csv")
print(io[, .(measure, n_tags = .N, mean_max = round(mean(max_abs_interaction_logit), 2),
             n_prob_gt025 = sum(prob_gt_0.25 >= .95))])
print(io[measure == "cross_measure"])

cat("\n=== LMM comparison summary\n")
print(re("lmm_agreement_summary.csv"))
print(re("lmm_effect_concordance.csv"))

cat("\n=== ppcheck pooled\n")
print(re("ppcheck_pooled.csv"))

cat("\n=== sensitivity: constant phi vs phi ~ measure\n")
print(re("sensitivity_phi_measure_rates.csv")[model == "phi ~ measure"])
print(re("sensitivity_phi_measure_phi.csv"))
