# Targeted numbers for REPORT_f32.md (all tags) -- f32 rerun.
# This is report_numbers2.R with one change: the prior-sensitivity block is
# guarded with file.exists(), because the f32 rerun did not repeat the
# prior-sensitivity fits (they are a separate single-tag analysis and only the
# pre-f32 files exist in ../stats_blackout_bayes).  The original script is
# untouched; nothing here substitutes old results.
.args <- commandArgs(trailingOnly = FALSE)
.script <- sub("^--file=", "", .args[grepl("^--file=", .args)][1])
source(file.path(dirname(normalizePath(.script)), "bayes_common.R"))
G <- OUT
rd <- function(p) if (file.exists(p)) read.csv(p, stringsAsFactors = FALSE) else NULL

cs <- rd(file.path(G, "comparison_summary.csv"))
cat("=== comparison_summary ===\n")
print(cs[cs$metric %in% c("fits", "fits_all_params_ok", "fits_fixed_effects_ok",
                          "divergences_total", "rhat_max_all_max",
                          "ess_bulk_min_all_min", "rhat_max_fixed_max",
                          "ess_bulk_min_fixed_min",
                          "contrast_sign_agreement_LMM_vs_Bayes_ppscale",
                          "contrast_sign_agreement_LMM_vs_Bayes_logitscale",
                          "contrast_sign_agreement_reducedBin_vs_Bayes",
                          "cell_pattern_rank_corr_median",
                          "cell_pattern_rank_corr_min",
                          "lens_mean_ordering_agree_tags",
                          "prompt_mean_ordering_agree_tags"),
        c("metric", "n", "value")], row.names = FALSE)
cat("\n=== type III evidence by effect ===\n")
ev <- rd(file.path(G, "comparison_type3_evidence.csv"))
print(aggregate(cbind(n_CrI_excl, n_contrasts) ~ effect, data = ev, FUN = sum),
      row.names = FALSE)
cat("\nLMM sig but Bayes not all-CrI-excluded, counts by effect:\n")
ev$lmm_only <- ev$lmm_sig & !ev$bayes_strong
print(aggregate(cbind(lmm_only, bayes_strong) ~ effect, data = ev, FUN = sum),
      row.names = FALSE)

cat("\n=== interaction evidence per tag (n CrI excl / n) ===\n")
ie <- rd(file.path(G, "comparison_interaction_evidence.csv"))
w <- reshape(ie[, c("tag", "contrast_family", "n_CrI_excl", "n")],
             idvar = "tag", timevar = "contrast_family", direction = "wide")
print(w, row.names = FALSE)

cat("\n=== key claims summary ===\n")
kc <- rd(file.path(G, "comparison_key_claims.csv"))
for (cl in unique(kc$claim)) {
  z <- kc[kc$claim == cl, ]
  p <- pmax(z$p_a_lt_b, z$p_a_gt_b)
  cat(sprintf("%-38s n=%2d median_diff=%7.2f pp [%7.2f,%7.2f] prob_med=%.3f strong=%2d\n",
              cl, nrow(z), median(z$diff_pp_median), median(z$diff_pp_lwr),
              median(z$diff_pp_upr), median(p), sum(p >= 0.975)))
}
cat("\nweak direction claims (prob<0.975):\n")
z <- kc[pmax(kc$p_a_lt_b, kc$p_a_gt_b) < 0.975, ]
print(z[, c("tag", "claim", "diff_pp_median", "p_a_lt_b", "p_a_gt_b")],
      row.names = FALSE)

cat("\n=== LMM vs Bayes contrast disagreements (pp scale) ===\n")
lc <- rd(file.path(G, "comparison_lmm_contrasts.csv"))
print(lc[!lc$agree_lmm_bayes,
         c("tag", "lens_lang", "contrast", "estimate_lmm", "p_lmm",
           "bayes_pp_diff", "bayes_median_logit", "pd")], row.names = FALSE)
cat("\nLMM p<.05 but Bayes pp-scale CrI includes 0:\n")
print(lc[lc$lmm_sig & !lc$bayes_sig_pp,
         c("tag", "lens_lang", "contrast", "estimate_lmm", "p_lmm",
           "bayes_pp_diff", "bayes_pp_lwr", "bayes_pp_upr", "pd")], row.names = FALSE)
cat("\nBayes pp-scale CrI excludes 0 but LMM p>=.05:\n")
print(lc[!lc$lmm_sig & lc$bayes_sig_pp,
         c("tag", "lens_lang", "contrast", "estimate_lmm", "p_lmm",
           "bayes_pp_diff", "bayes_pp_lwr", "bayes_pp_upr", "pd")], row.names = FALSE)

cat("\n=== reduced binomial vs Bayes disagreements ===\n")
print(lc[!lc$agree_reduced_bayes,
         c("tag", "lens_lang", "contrast", "estimate_reduced", "p_reduced",
           "bayes_pp_diff", "pd")], row.names = FALSE)

cat("\n=== random-effect SDs across tags ===\n")
rf <- rd(file.path(G, "bayes_random.csv"))
sds <- rf[rf$class == "sd", ]
print(aggregate(Estimate ~ parameter, data = sds, FUN = function(x)
  round(c(min = min(x), median = median(x), max = max(x)), 3)), row.names = FALSE)

cat("\n=== prior sensitivity ===\n")
if (file.exists(file.path(G, "prior_sensitivity_summary.txt"))) {
  print(readLines(file.path(G, "prior_sensitivity_summary.txt")))
} else {
  cat("(not rerun for f32; pre-f32 analysis lives in ../stats_blackout_bayes/)\n")
}

cat("\n=== marginal rates: posterior vs empirical (all tags, max abs diff) ===\n")
mr <- rd(file.path(G, "bayes_marginal_rates.csv"))
d <- aggregate(cbind(diff = abs(mr$pp - mr$empirical_pp)) ~ tag, data = mr,
               FUN = function(x) c(max = max(x), mean = mean(x)))
print(data.frame(tag = d$tag, max_abs_pp = round(d$diff[, "max"], 2),
                 mean_abs_pp = round(d$diff[, "mean"], 3)), row.names = FALSE)

cat("\n=== cell pattern rank correlation per tag (LMM empirical 9 cells vs Bayes pp) ===\n")
cc <- rd(file.path(G, "comparison_cells.csv"))
cors <- tapply(seq_len(nrow(cc)), cc$tag, function(i)
  suppressWarnings(cor(cc$lmm_empirical_pp[i], cc$bayes_pp[i], method = "spearman")))
print(round(cors, 4))

cat("\n=== per-tag lens/prompt posterior rates with 95% CrI ===\n")
mr2 <- mr[mr$factor %in% c("lens_lang", "prompt_lang"), ]
print(mr2[, c("tag", "factor", "level", "pp", "lwr", "upr", "empirical_pp")],
      row.names = FALSE)
