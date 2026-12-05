# 20_batch_fit.R -- fit the stacked beta-binomial GLMM for a batch of tags.
# Usage: Rscript 20_batch_fit.R "tagA,tagB,..." batch_name
# - first tag in the batch compiles the Stan model; subsequent tags reuse it via update()
# - writes fits/rates_<tag>.rds, fits/phi_<tag>.rds, results/fixef_<tag>.csv,
#   results/obs_cells_<tag>.csv, results/ppcheck_<tag>.csv, results/diag_<batch>.csv
suppressPackageStartupMessages({library(brms); library(data.table); library(posterior)})
args_all <- commandArgs(trailingOnly = FALSE)
this <- sub("^--file=", "", args_all[grep("^--file=", args_all)])
work <- normalizePath(file.path(dirname(this), ".."))
source(file.path(work, "scripts", "bb_common.R"))

args <- commandArgs(trailingOnly = TRUE)
tags <- strsplit(args[1], ",")[[1]]
batch <- if (length(args) >= 2) args[2] else paste0("batch_", format(Sys.time(), "%H%M"))

fits_dir <- file.path(work, "fits")
res_dir <- file.path(work, "results")
dir.create(fits_dir, showWarnings = FALSE)
dir.create(res_dir, showWarnings = FALSE)

cat("batch:", batch, " tags:", paste(tags, collapse = ","), "\n")
dat <- fread(data_file(work))
stopifnot(all(tags %in% dat$tag))

diag_rows <- list()
fit_prev <- NULL
fit_stepsize <- 0.1
last_stepsize <- function(fit) {
  sp <- rstan::get_sampler_params(fit$fit, inc_warmup = FALSE)[[1]]
  stats::median(sp[, "stepsize__"])
}
diag_file <- file.path(res_dir, paste0("diag_", batch, ".csv"))
if (file.exists(diag_file)) file.remove(diag_file)
for (i in seq_along(tags)) {
  tag <- tags[i]
  lab <- bb_labeller(tag)
  sel <- dat$tag == tag
  if (sum(sel) != 900) stop("unexpected row count for ", tag)
  long <- build_long(dat[sel])
  seed <- 20241125L + match(tag, CORE_TAGS) * 7L
  cat(sprintf("\n[%s] tag %s (%d/%d) rows %d seed %d\n", format(Sys.time(), "%H:%M:%S"),
              tag, i, length(tags), nrow(long), seed))
  t0 <- Sys.time()
  fit <- tryCatch({
    if (is.null(fit_prev)) {
      bb_fit(long, tag, seed, chains = 4, iter = 2000, warmup = 600, cores = 4,
             stepsize = fit_stepsize)
    } else {
      bb_fit(long, tag, seed, fit0 = fit_prev, chains = 4, iter = 2000,
             warmup = 600, cores = 4, stepsize = fit_stepsize)
    }
  }, error = function(e) e)
  el <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  if (inherits(fit, "error")) {
    msg <- conditionMessage(fit)
    cat("  FIT FAILED:", msg, "\n")
    diag_rows[[length(diag_rows) + 1]] <- data.table(
      tag = tag, model = "bb_phi_measure", elapsed_sec = round(el, 1),
      n_chains = NA_integer_, iter = NA_integer_, warmup = NA_integer_,
      divergences = NA_integer_, frac_divergent = NA_real_, max_rhat = NA_real_,
      n_rhat_gt_1.01 = NA_integer_, min_ess_bulk = NA_real_,
      min_ess_tail = NA_real_, n_ess_bulk_lt_400 = NA_integer_,
      n_ess_tail_lt_400 = NA_integer_, tdmean_warmup = NA_real_,
      tdmax_warmup = NA_integer_, tdmean_sampling = NA_real_,
      tdmax_sampling = NA_integer_, n_td_max_sampling = NA_integer_,
      min_ebfmi = NA_real_, max_ebfmi = NA_real_, error = msg)
    next
  }
  fit_prev <- fit
  fit_stepsize <- tryCatch(last_stepsize(fit), error = function(e) fit_stepsize)
  cat(sprintf("  fit done in %.1f min (init stepsize for next: %.4f)\n", el / 60, fit_stepsize))

  dg <- bb_diag(fit, tag, elapsed = el)
  diag_rows[[length(diag_rows) + 1]] <- dg
  cat(sprintf("  rhat max %.4f | min ESS %d | divergences %d\n",
              dg$max_rhat, as.integer(dg$min_ess_bulk), dg$divergences))

  # fixed effects (mu + phi)
  fx <- as.data.frame(fixef(fit))
  fwrite(as.data.table(fx, keep.rownames = "parameter"),
         file.path(res_dir, paste0("fixef_", lab, ".csv")))
  dr <- posterior::as_draws_df(fit)
  sd_params <- grep("^sd_", names(dr), value = TRUE)
  if (length(sd_params)) {
    sdc <- as.data.table(posterior::summarise_draws(
      dr[, sd_params],
      mean = ~ mean(.x), q2.5 = ~ posterior::quantile2(.x, probs = 0.025),
      q97.5 = ~ posterior::quantile2(.x, probs = 0.975)))
    sdc[, tag := tag]
    fwrite(sdc, file.path(res_dir, paste0("varcorr_", lab, ".csv")))
  } else {
    fwrite(data.table(), file.path(res_dir, paste0("varcorr_", lab, ".csv")))
  }

  # model-implied rates and phi draws on the balanced 36-cell grid
  grid <- bb_grid()
  rate_draws <- bb_rate_draws(fit, grid)
  saveRDS(rate_draws, file.path(fits_dir, paste0("rates_", lab, ".rds")))
  phi_draws <- bb_phi_draws(fit, grid)
  saveRDS(phi_draws, file.path(fits_dir, paste0("phi_", lab, ".rds")))

  # observed cell-level rates
  oc <- obs_cell_rates(long)
  oc[, tag := tag]
  fwrite(oc, file.path(res_dir, paste0("obs_cells_", lab, ".csv")))

  # posterior predictive check: replicate counts for the observed rows
  nd <- as.data.frame(long)
  pp <- posterior_predict(fit, newdata = nd, ndraws = 500, re_formula = NULL)
  ppc <- rbindlist(lapply(MEASURES, function(m) {
    idx <- which(long$measure == m)
    obs <- long$matches[idx]
    pred <- pp[, idx, drop = FALSE]
    pred_mean <- colMeans(pred)
    obs_zero <- mean(obs == 0)
    pred_zero <- mean(pred == 0)
    # distributional summaries of observed vs replicated
    obs_q <- quantile(obs, c(.05, .5, .95, .99))
    pred_q <- apply(pred, 2, quantile, probs = c(.05, .5, .95, .99))
    data.table(tag = tag, measure = m,
               obs_mean = round(mean(obs), 3), pred_mean = round(mean(pred_mean), 3),
               obs_var = round(var(obs), 2),
               pred_var_mean = round(mean(apply(pred, 2, var)), 2),
               obs_zero_frac = round(obs_zero, 4),
               pred_zero_frac = round(pred_zero, 4),
               obs_q05 = round(obs_q[1], 2), obs_q50 = round(obs_q[2], 2),
               obs_q95 = round(obs_q[3], 2), obs_q99 = round(obs_q[4], 2),
               pred_q05_mean = round(mean(pred_q[1, ]), 2),
               pred_q50_mean = round(mean(pred_q[2, ]), 2),
               pred_q95_mean = round(mean(pred_q[3, ]), 2),
               pred_q99_mean = round(mean(pred_q[4, ]), 2))
  }))
  fwrite(ppc, file.path(res_dir, paste0("ppcheck_", lab, ".csv")))

  # incremental diagnostics append so partial progress survives failures
  fwrite(diag_rows[[length(diag_rows)]], diag_file, append = TRUE)
  rm(fit, pp, rate_draws, phi_draws)
  gc()
}
cat("\nbatch", batch, "finished.\n")
