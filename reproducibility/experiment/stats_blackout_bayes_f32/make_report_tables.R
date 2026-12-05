# Print Markdown tables for REPORT.md
.args <- commandArgs(trailingOnly = FALSE)
.script <- sub("^--file=", "", .args[grepl("^--file=", .args)][1])
source(file.path(dirname(normalizePath(.script)), "bayes_common.R"))
G <- OUT
rd <- function(p) read.csv(p, stringsAsFactors = FALSE)
dg <- rd(file.path(G, "bayes_diagnostics.csv"))
dg <- dg[match(TAGS, dg$tag), ]
cat("### fit status table\n")
cat("| tag | seconds | divergences | max Rhat (fixed) | min ESS (fixed) | max Rhat (all) | min ESS (all) |\n")
cat("|---|---|---|---|---|---|---|\n")
for (i in seq_len(nrow(dg))) cat(sprintf("| %s | %.0f | %d | %.4f | %.0f | %.4f | %.0f |\n",
  dg$tag[i], dg$seconds[i], dg$divergences[i], dg$fixed_max_rhat[i],
  dg$fixed_min_ess[i], dg$rhat_max_all[i], dg$ess_bulk_min[i]))

mr <- rd(file.path(G, "bayes_marginal_rates.csv"))
cat("\n### lens rates table (pp, median [95% CrI], empirical)\n")
cat("| tag | lens en | lens zh | lens ru | empirical en/zh/ru |\n|---|---|---|---|---|\n")
for (tg in TAGS) {
  z <- mr[mr$tag == tg & mr$factor == "lens_lang", ]
  z <- z[match(LEVELS, z$level), ]
  cat(sprintf("| %s | %.2f [%.2f, %.2f] | %.2f [%.2f, %.2f] | %.2f [%.2f, %.2f] | %.2f / %.2f / %.2f |\n",
    tg, z$pp[1], z$lwr[1], z$upr[1], z$pp[2], z$lwr[2], z$upr[2],
    z$pp[3], z$lwr[3], z$upr[3], z$empirical_pp[1], z$empirical_pp[2], z$empirical_pp[3]))
}
cat("\n### prompt rates table (pp, median [95% CrI], empirical)\n")
cat("| tag | prompt en | prompt zh | prompt ru | empirical en/zh/ru |\n|---|---|---|---|---|\n")
for (tg in TAGS) {
  z <- mr[mr$tag == tg & mr$factor == "prompt_lang", ]
  z <- z[match(LEVELS, z$level), ]
  cat(sprintf("| %s | %.2f [%.2f, %.2f] | %.2f [%.2f, %.2f] | %.2f [%.2f, %.2f] | %.2f / %.2f / %.2f |\n",
    tg, z$pp[1], z$lwr[1], z$upr[1], z$pp[2], z$lwr[2], z$upr[2],
    z$pp[3], z$lwr[3], z$upr[3], z$empirical_pp[1], z$empirical_pp[2], z$empirical_pp[3]))
}

ie <- rd(file.path(G, "comparison_interaction_evidence.csv"))
cat("\n### interaction evidence per tag\n")
cat("| tag | prompt x lens (of 9) | prompt x family (of 9) | lens x family (of 9) | 3-way (of 27) |\n|---|---|---|---|---|\n")
for (tg in TAGS) {
  z <- ie[ie$tag == tg, ]
  f <- function(cf) { v <- z$n_CrI_excl[z$contrast_family == cf]; if (length(v)) v else NA }
  n <- function(cf) { v <- z$n[z$contrast_family == cf]; if (length(v)) v else NA }
  cat(sprintf("| %s | %d/%d | %d/%d | %d/%d | %d/%d |\n", tg,
    f("interaction_prompt_lens"), n("interaction_prompt_lens"),
    f("interaction_prompt_family"), n("interaction_prompt_family"),
    f("interaction_lens_family"), n("interaction_lens_family"),
    f("interaction_three_way"), n("interaction_three_way")))
}

kc <- rd(file.path(G, "comparison_key_claims.csv"))
cat("\n### key claims table\n")
cat("| claim | median diff (pp) [IQR of tag-level 95% CrI bounds] | tags with pd>=0.975 |\n|---|---|---|\n")
for (cl in unique(kc$claim)) {
  z <- kc[kc$claim == cl, ]
  p <- pmax(z$p_a_lt_b, z$p_a_gt_b)
  cat(sprintf("| %s | %.2f [%.2f, %.2f] | %d/%d |\n", cl, median(z$diff_pp_median),
    median(z$diff_pp_lwr), median(z$diff_pp_upr), sum(p >= 0.975), nrow(z)))
}

ev <- rd(file.path(G, "comparison_type3_evidence.csv"))
cat("\n### evidence summary table\n")
cat("| effect | LMM significant (of 12) | Bayes all-contrasts-resolved (of 12) | contrasts with CrI excluding 0 |\n|---|---|---|---|\n")
for (eff in unique(ev$effect)) {
  z <- ev[ev$effect == eff, ]
  cat(sprintf("| %s | %d/12 | %d/12 | %d/%d |\n", eff, sum(z$lmm_sig),
    sum(z$bayes_strong), sum(z$n_CrI_excl), sum(z$n_contrasts)))
}
cat("\nDONE TABLES\n")
