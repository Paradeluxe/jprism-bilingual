# Extract the numbers needed for REPORT.md from the consolidated Bayesian and
# comparison CSVs.  Prints a digest; also writes summary_by_tag.csv.
.args <- commandArgs(trailingOnly = FALSE)
.script <- sub("^--file=", "", .args[grepl("^--file=", .args)][1])
source(file.path(dirname(normalizePath(.script)), "bayes_common.R"))

rd <- function(p) if (file.exists(p)) read.csv(p, stringsAsFactors = FALSE) else NULL
G <- OUT

st <- rd(file.path(G, "bayes_status.csv"))
dg <- rd(file.path(G, "bayes_diagnostics.csv"))
mr <- rd(file.path(G, "bayes_marginal_rates.csv"))
ct <- rd(file.path(G, "bayes_contrasts.csv"))
ce <- rd(file.path(G, "bayes_cells.csv"))
cs <- rd(file.path(G, "comparison_summary.csv"))
ev <- rd(file.path(G, "comparison_type3_evidence.csv"))
lc <- rd(file.path(G, "comparison_lmm_contrasts.csv"))
kc <- rd(file.path(G, "comparison_key_claims.csv"))
ie <- rd(file.path(G, "comparison_interaction_evidence.csv"))
ps <- rd(file.path(G, "prior_sensitivity_summary.csv"))
if (!is.null(ps)) {
  for (cl in grep("^sign_flip|^CrI_excl_change", names(ps), value = TRUE)) {
    ps[[cl]] <- as.logical(ps[[cl]])
  }
}
if (!is.null(st) && !is.null(dg)) {
  extra <- dg[, intersect(c("tag", "fixed_max_rhat", "fixed_min_ess",
                            "random_max_rhat", "random_min_ess"), names(dg))]
  if (ncol(extra) > 1) st <- merge(st, extra, by = "tag", all.x = TRUE)
}

cat("========== 1. FIT STATUS ==========\n")
if (!is.null(st)) {
  cols <- intersect(c("tag", "status", "seconds", "divergences", "rhat_max_all",
                      "ess_bulk_min", "fixed_max_rhat", "fixed_min_ess",
                      "random_max_rhat", "random_min_ess"), names(st))
  print(st[, cols], row.names = FALSE)
  cat("OK fits:", sum(st$status == "OK"), "/", nrow(st), "\n")
  cat("total divergences:", sum(st$divergences, na.rm = TRUE), "\n")
  cat("max Rhat (all):", signif(max(st$rhat_max_all, na.rm = TRUE), 4),
      " min bulk ESS (all):", signif(min(st$ess_bulk_min, na.rm = TRUE), 4), "\n")
  if ("fixed_max_rhat" %in% names(st)) {
    cat("max Rhat (fixed only):", signif(max(st$fixed_max_rhat, na.rm = TRUE), 4),
        " min bulk ESS (fixed only):", signif(min(st$fixed_min_ess, na.rm = TRUE), 4), "\n")
    cat("tags with fixed-effect Rhat>=1.01 or fixed ESS<400:",
        paste(st$tag[st$fixed_max_rhat >= 1.01 | st$fixed_min_ess < 400],
              collapse = "; "), "\n")
    cat("tags with random-effect Rhat>=1.01 or random ESS<400:",
        paste(st$tag[st$random_max_rhat >= 1.01 | st$random_min_ess < 400],
              collapse = "; "), "\n")
  }
  cat("max treedepth hits / mean accept (from diagnostics):\n")
  if (!is.null(dg)) print(dg[, c("tag", "max_treedepth", "mean_accept_stat")], row.names = FALSE)
}

cat("\n========== 2. MARGINAL POSTERIOR RATES vs EMPIRICAL (%) ==========\n")
if (!is.null(mr)) {
  for (tg in unique(mr$tag)) {
    z <- mr[mr$tag == tg, ]
    cat("\n--", tg, "--\n")
    print(z[, c("factor", "level", "pp", "lwr", "upr", "empirical_pp")],
          row.names = FALSE)
    cat("max |posterior pp - empirical|:",
        signif(max(abs(z$pp - z$empirical_pp)), 3), "\n")
  }
}

cat("\n========== 3. CONTRAST EVIDENCE (95% CrI excludes 0) ==========\n")
if (!is.null(ct)) {
  tab <- aggregate(CrI95_excludes_0 ~ tag + contrast_family, data = ct, FUN = sum)
  tab_n <- aggregate(CrI95_excludes_0 ~ tag + contrast_family, data = ct, FUN = length)
  tab$n <- tab_n$CrI95_excludes_0
  tab$frac <- round(tab$CrI95_excludes_0 / tab$n, 3)
  print(tab, row.names = FALSE)
  cat("\ncontrasts with CrI excluding 0 by family (sum over tags):\n")
  print(aggregate(cbind(CrI95_excludes_0, n) ~ contrast_family, data = tab, FUN = sum))
}

cat("\n========== 4. INTERACTION EVIDENCE PER TAG ==========\n")
if (!is.null(ie)) {
  w <- reshape(ie[, c("tag", "contrast_family", "n_CrI_excl", "n")],
               idvar = "tag", timevar = "contrast_family", direction = "wide")
  print(w, row.names = FALSE)
}

cat("\n========== 5. LMM / REDUCED-BINOMIAL AGREEMENT ==========\n")
if (!is.null(cs)) print(cs, row.names = FALSE)
if (!is.null(lc)) {
  cat("\npp-scale sign disagreements (LMM vs Bayes):\n")
  print(lc[!lc$agree_lmm_bayes,
           c("tag", "lens_lang", "contrast", "estimate_lmm", "p_lmm",
             "bayes_pp_diff", "bayes_median_logit")], row.names = FALSE)
  cat("\nsignificance below LMM p<.05 but Bayes CrI includes 0 (simple contrasts):\n")
  print(lc[lc$lmm_sig & !lc$bayes_CrI_excludes_0,
           c("tag", "lens_lang", "contrast", "estimate_lmm", "p_lmm",
             "bayes_pp_diff", "pd")], row.names = FALSE)
}

cat("\n========== 6. TYPE III EVIDENCE vs LMM ==========\n")
if (!is.null(ev)) {
  print(aggregate(cbind(n_CrI_excl, n_contrasts, max_pd) ~ effect, data = ev,
                  FUN = function(x) round(c(min = min(x), median = median(x),
                                            max = max(x)), 3)), row.names = FALSE)
  cat("\nLMM-significant but not Bayes-strong by effect:\n")
  print(ev[ev$lmm_sig & !ev$bayes_strong,
           c("tag", "effect", "lmm_p", "n_CrI_excl", "n_contrasts", "max_pd")],
        row.names = FALSE)
  cat("\nBayes-strong but LMM not significant by effect:\n")
  print(ev[!ev$lmm_sig & ev$bayes_strong, c("tag", "effect", "lmm_p")],
        row.names = FALSE)
}

cat("\n========== 7. KEY CLAIMS (direction) ==========\n")
if (!is.null(kc)) {
  for (cl in unique(kc$claim)) {
    z <- kc[kc$claim == cl, ]
    cat(sprintf("%-38s tags=%2d  median_diff=%7.2f pp  [%7.2f, %7.2f]  prob_dir median=%.3f  n_strong(>=.975)=%d\n",
                cl, nrow(z), median(z$diff_pp_median), median(z$diff_pp_lwr),
                median(z$diff_pp_upr), median(max(z$p_a_lt_b, z$p_a_gt_b)),
                sum(pmax(z$p_a_lt_b, z$p_a_gt_b) >= 0.975)))
  }
  cat("\ntags where the direction probability is <0.975 for a claim:\n")
  z <- kc[pmax(kc$p_a_lt_b, kc$p_a_gt_b) < 0.975, ]
  if (nrow(z)) print(z[, c("tag", "claim", "diff_pp_median", "p_a_lt_b",
                           "p_a_gt_b")], row.names = FALSE) else cat("(none)\n")
}

cat("\n========== 8. RANDOM-EFFECT SDs ACROSS TAGS ==========\n")
rf <- rd(file.path(G, "bayes_random.csv"))
if (!is.null(rf)) {
  sds <- rf[rf$class == "sd", ]
  print(aggregate(Estimate ~ parameter, data = sds, FUN = function(x)
    round(c(min = min(x), median = median(x), max = max(x)), 3)), row.names = FALSE)
}

cat("\n========== 9. PRIOR SENSITIVITY ==========\n")
if (!is.null(ps)) {
  cat("max|shift| logit 1 vs 1.5:", signif(max(ps$max_abs_shift_logit), 4), "\n")
  cat("sign flips (1 vs 1.5):", sum(ps$sign_flip_1, na.rm = TRUE),
      " (2 vs 1.5):", sum(ps$sign_flip_2, na.rm = TRUE), "\n")
  cat("CrI-exclusion changes (1 vs 1.5):", sum(ps$CrI_excl_change_1, na.rm = TRUE),
      " (2 vs 1.5):", sum(ps$CrI_excl_change_2, na.rm = TRUE), "\n")
  fl <- ps[ps$sign_flip_1 | ps$sign_flip_2,
           c("contrast_family", "contrast", "est_logit_median.p1.5",
             "est_logit_median.p1", "est_logit_median.p2")]
  cat("\nflipped contrasts:\n"); print(fl, row.names = FALSE)
}
if (file.exists(file.path(G, "prior_sensitivity_summary.txt"))) {
  cat("\n"); print(readLines(file.path(G, "prior_sensitivity_summary.txt")))
}

cat("\n========== 10. WRITE BY-TAG SUMMARY ==========\n")
if (!is.null(st) && !is.null(mr)) {
  lens <- mr[mr$factor == "lens_lang", ]
  prom <- mr[mr$factor == "prompt_lang", ]
  out <- data.frame(tag = st$tag,
                    status = st$status,
                    seconds = st$seconds,
                    divergences = st$divergences,
                    rhat_max_all = st$rhat_max_all,
                    ess_bulk_min = st$ess_bulk_min,
                    stringsAsFactors = FALSE)
  for (lv in LEVELS) {
    z <- lens[lens$level == lv, c("tag", "pp", "lwr", "upr", "empirical_pp")]
    m <- match(out$tag, z$tag)
    out[[paste0("lens_", lv, "_pp")]] <- z$pp[m]
    out[[paste0("lens_", lv, "_lwr")]] <- z$lwr[m]
    out[[paste0("lens_", lv, "_upr")]] <- z$upr[m]
    out[[paste0("lens_", lv, "_emp")]] <- z$empirical_pp[m]
  }
  for (lv in LEVELS) {
    z <- prom[prom$level == lv, c("tag", "pp", "lwr", "upr", "empirical_pp")]
    m <- match(out$tag, z$tag)
    out[[paste0("prompt_", lv, "_pp")]] <- z$pp[m]
    out[[paste0("prompt_", lv, "_lwr")]] <- z$lwr[m]
    out[[paste0("prompt_", lv, "_upr")]] <- z$upr[m]
    out[[paste0("prompt_", lv, "_emp")]] <- z$empirical_pp[m]
  }
  write.csv(out, file.path(G, "summary_by_tag.csv"), row.names = FALSE)
  print(out[, c("tag", "status", "lens_en_pp", "lens_zh_pp", "lens_ru_pp",
                "prompt_en_pp", "prompt_zh_pp", "prompt_ru_pp")], row.names = FALSE)
}
cat("\nEXTRACT DONE\n")
