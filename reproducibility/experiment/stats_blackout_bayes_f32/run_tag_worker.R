# Fit + post-process a subset of tags for the Bayesian full binomial GLMM.
# Designed to run in parallel worker processes: each tag writes its own files
# under per_tag/, and merge_bayes_outputs.R consolidates them afterwards.
#
# Usage: Rscript run_tag_worker.R tag1,tag2,tag3 [--force]
#
# Outputs (per_tag/):
#   <tag>_diagnostics.csv, <tag>_fixed.csv, <tag>_random.csv,
#   <tag>_cells.csv, <tag>_marginal_rates.csv, <tag>_contrasts.csv,
#   draws_cells_<tag>.rds, <tag>_status.txt
# qwen3-8b is post-processed from the saved pilot fit when available (no refit).

.args <- commandArgs(trailingOnly = FALSE)
.script <- sub("^--file=", "", .args[grepl("^--file=", .args)][1])
source(file.path(dirname(normalizePath(.script)), "bayes_common.R"))

bayes_setup(cores = 4)
trail <- commandArgs(trailingOnly = TRUE)
FORCE <- "--force" %in% trail
WANT <- trail[!grepl("^--", trail)]
if (!length(WANT)) stop("usage: run_tag_worker.R tag1,tag2 [--force]")
TAG_LIST <- intersect(unlist(strsplit(WANT, ",", fixed = TRUE)), TAGS)
if (!length(TAG_LIST)) stop("no matching tags")

PER <- file.path(OUT, "per_tag")
dir.create(PER, showWarnings = FALSE)

grid <- cell_grid()
cl <- contrast_weights(grid)
SEED <- 20261124
pilot_rds <- file.path(OUT, "pilot_qwen3-8b_fit.rds")

cat("=== worker tags:", paste(TAG_LIST, collapse = ", "), "===\n")
anchor <- NULL

for (tag in TAG_LIST) {
  cat("\n--- tag:", tag, "---\n")
  status_path <- file.path(PER, paste0(tag, "_status.txt"))
  d <- prep_tag(tag)
  res <- NULL

  if (tag == "qwen3-8b" && !FORCE && file.exists(pilot_rds)) {
    cat("post-processing saved pilot fit (no refit)\n")
    fit <- readRDS(pilot_rds)
    secs <- NA_real_
    pd <- file.path(OUT, "pilot_diagnostics.csv")
    if (file.exists(pd)) {
      pdd <- read.csv(pd, stringsAsFactors = FALSE)
      if (nrow(pdd)) secs <- pdd$seconds[1]
    }
    res <- list(fit = fit, seconds = secs, warnings = character(0))
  } else {
    res <- fit_bayes(d, tag, b_sd = 1.5, seed = SEED, iter = 2000, chains = 4,
                     adapt_delta = 0.95, max_treedepth = 12, update_from = anchor)
    if (is.null(res$fit)) {
      cat("  update-based fit failed, retrying fresh brm()\n")
      res <- fit_bayes(d, tag, b_sd = 1.5, seed = SEED, iter = 2000, chains = 4,
                       adapt_delta = 0.95, max_treedepth = 12, update_from = NULL)
    }
    if (!is.null(res$fit) && is.null(anchor)) anchor <- res$fit
  }

  if (is.null(res$fit)) {
    msg <- paste("FAILED:", paste(res$warnings, collapse = " | "))
    cat("  ", msg, "\n")
    writeLines(msg, status_path)
    write.csv(data.frame(tag = tag, status = "FAILED", seconds = NA_real_,
                         detail = msg, stringsAsFactors = FALSE),
              file.path(PER, paste0(tag, "_fail.csv")), row.names = FALSE)
    next
  }
  fit <- res$fit
  cat("  fit seconds:", res$seconds, "\n")

  diag <- fit_diagnostics(fit, tag, res$seconds, SEED, 1.5,
                          warnings = res$warnings)
  write.csv(diag, file.path(PER, paste0(tag, "_diagnostics.csv")), row.names = FALSE)
  write.csv(fixed_effects_table(fit, tag),
            file.path(PER, paste0(tag, "_fixed.csv")), row.names = FALSE)
  write.csv(random_effects_table(fit, tag),
            file.path(PER, paste0(tag, "_random.csv")), row.names = FALSE)

  logit_draws <- cell_logit_draws(fit, grid)
  saveRDS(logit_draws, file.path(PER, paste0("draws_cells_", tag, ".rds")))

  sc <- summarise_cells(logit_draws, grid, d)
  sc$cells$tag <- tag; sc$marginal$tag <- tag
  write.csv(sc$cells[, c("tag", "cell", "prompt_lang", "lens_lang", "item_type",
                         "empirical_rate", "empirical_pp", "pp", "pp_mean",
                         "pp_lwr", "pp_upr")],
            file.path(PER, paste0(tag, "_cells.csv")), row.names = FALSE)
  write.csv(sc$marginal[, c("tag", "factor", "level", "pp", "pp_mean", "lwr",
                            "upr", "empirical_pp")],
            file.path(PER, paste0(tag, "_marginal_rates.csv")), row.names = FALSE)

  ct <- summarise_contrasts(logit_draws, grid, cl)
  ct$tag <- tag
  write.csv(ct[, c("tag", "contrast_family", "contrast", "est_logit_median",
                   "est_logit_mean", "logit_lwr", "logit_upr", "OR_median",
                   "OR_lwr", "OR_upr", "pp_diff_median", "pp_diff_lwr",
                   "pp_diff_upr", "p_pos", "p_neg", "pd", "CrI95_excludes_0",
                   "n_draws")],
            file.path(PER, paste0(tag, "_contrasts.csv")), row.names = FALSE)

  write.csv(data.frame(tag = tag, status = "OK", seconds = res$seconds,
                       divergences = diag$divergences,
                       rhat_max_all = diag$rhat_max_all,
                       ess_bulk_min = diag$ess_bulk_min,
                       stringsAsFactors = FALSE),
            file.path(PER, paste0(tag, "_status.csv")), row.names = FALSE)
  writeLines(sprintf("OK seconds=%s divergences=%s rhat_max=%s ess_min=%s",
                     res$seconds, diag$divergences,
                     signif(diag$rhat_max_all, 5), signif(diag$ess_bulk_min, 5)),
             status_path)
  cat(sprintf("  done: div=%s rhat=%.4f ess_min=%.0f\n", diag$divergences,
              diag$rhat_max_all, diag$ess_bulk_min))
  rm(fit, logit_draws); gc(verbose = FALSE)
}

cat("\nWORKER DONE\n")
