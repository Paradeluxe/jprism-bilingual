# 21_refit_tag.R -- refit specific tags with explicit sampler settings (robustness runs).
# Usage: Rscript 21_refit_tag.R "tagA,tagB" run_name [warmup] [max_td] [adapt_delta]
# Writes the same per-tag outputs as 20_batch_fit.R (overwriting them on success).
suppressPackageStartupMessages({library(brms); library(data.table); library(posterior)})
args_all <- commandArgs(trailingOnly = FALSE)
this <- sub("^--file=", "", args_all[grep("^--file=", args_all)])
work <- normalizePath(file.path(dirname(this), ".."))
source(file.path(work, "scripts", "bb_common.R"))

args <- commandArgs(trailingOnly = TRUE)
tags <- strsplit(args[1], ",")[[1]]
run_name <- if (length(args) >= 2) args[2] else paste0("refit_", format(Sys.time(), "%H%M"))
warmup_n <- if (length(args) >= 3) as.integer(args[3]) else 600L
max_td_n <- if (length(args) >= 4) as.integer(args[4]) else 12L
ad <- if (length(args) >= 5) as.numeric(args[5]) else 0.95
phi_mode <- if (length(args) >= 6) args[6] else "measure"
phi_measure <- identical(phi_mode, "measure")
ss_init <- if (length(args) >= 7) as.numeric(args[7]) else 0.04

fits_dir <- file.path(work, "fits"); res_dir <- file.path(work, "results")
dir.create(fits_dir, showWarnings = FALSE); dir.create(res_dir, showWarnings = FALSE)
cat("run:", run_name, "tags:", paste(tags, collapse = ","),
    "warmup:", warmup_n, "max_td:", max_td_n, "adapt_delta:", ad,
    "phi_mode:", phi_mode, "init_stepsize:", ss_init, "\n")

dat <- fread(data_file(work))
diag_file <- file.path(res_dir, paste0("diag_", run_name, ".csv"))
if (file.exists(diag_file)) file.remove(diag_file)

fit_prev <- NULL; fit_stepsize <- ss_init
last_stepsize <- function(fit) {
  sp <- rstan::get_sampler_params(fit$fit, inc_warmup = FALSE)[[1]]
  stats::median(sp[, "stepsize__"])
}
for (i in seq_along(tags)) {
  tag <- tags[i]; lab <- bb_labeller(tag)
  sel <- dat$tag == tag
  long <- build_long(dat[sel])
  seed <- 20241125L + match(tag, CORE_TAGS) * 7L
  cat(sprintf("\n[%s] tag %s (%d/%d) rows %d seed %d\n", format(Sys.time(), "%H:%M:%S"),
              tag, i, length(tags), nrow(long), seed))
  t0 <- Sys.time()
  fit <- tryCatch({
    if (is.null(fit_prev)) {
      brm(bb_formula(phi_measure), family = beta_binomial(), data = long,
          prior = bb_priors(phi_measure), chains = 4, iter = 2000, warmup = warmup_n,
          cores = 4, seed = seed,
          control = list(adapt_delta = ad, max_treedepth = max_td_n, stepsize = fit_stepsize),
          refresh = 0, silent = 2)
    } else {
      update(fit_prev, newdata = long, prior = bb_priors(phi_measure), chains = 4,
             iter = 2000, warmup = warmup_n, cores = 4, seed = seed,
             control = list(adapt_delta = ad, max_treedepth = max_td_n, stepsize = fit_stepsize),
             refresh = 0, silent = 2, recompile = FALSE, file = NULL)
    }
  }, error = function(e) e)
  el <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  if (inherits(fit, "error")) {
    cat("  FIT FAILED:", conditionMessage(fit), "\n")
    fwrite(data.table(tag = tag, model = "bb_phi_measure", elapsed_sec = round(el, 1),
                      error = conditionMessage(fit)), diag_file, append = TRUE)
    next
  }
  fit_prev <- fit
  fit_stepsize <- tryCatch(last_stepsize(fit), error = function(e) fit_stepsize)
  cat(sprintf("  fit done in %.1f min (next stepsize %.4f)\n", el / 60, fit_stepsize))
  dg <- bb_diag(fit, tag, elapsed = el, max_td = max_td_n)
  fwrite(dg, diag_file, append = TRUE)
  cat(sprintf("  rhat max %.4f | min ESS %d | divergences %d (sampling %d)\n",
              dg$max_rhat, as.integer(dg$min_ess_bulk), dg$divergences,
              dg$divergent_sampling))
  fx <- as.data.frame(fixef(fit))
  fwrite(as.data.table(fx, keep.rownames = "parameter"),
         file.path(res_dir, paste0("fixef_", lab, ".csv")))
  dr <- posterior::as_draws_df(fit)
  sd_params <- grep("^sd_", names(dr), value = TRUE)
  sdc <- as.data.table(posterior::summarise_draws(
    dr[, sd_params], mean = ~mean(.x),
    q2.5 = ~posterior::quantile2(.x, probs = 0.025),
    q97.5 = ~posterior::quantile2(.x, probs = 0.975)))
  sdc[, tag := tag]
  fwrite(sdc, file.path(res_dir, paste0("varcorr_", lab, ".csv")))

  grid <- bb_grid()
  rate_draws <- bb_rate_draws(fit, grid)
  saveRDS(rate_draws, file.path(fits_dir, paste0("rates_", lab, ".rds")))
  phi_draws <- bb_phi_draws(fit, grid)
  saveRDS(phi_draws, file.path(fits_dir, paste0("phi_", lab, ".rds")))

  oc <- obs_cell_rates(long); oc[, tag := tag]
  fwrite(oc, file.path(res_dir, paste0("obs_cells_", lab, ".csv")))

  nd <- as.data.frame(long)
  pp <- posterior_predict(fit, newdata = nd, ndraws = 500, re_formula = NULL)
  ppc <- rbindlist(lapply(MEASURES, function(m) {
    idx <- which(long$measure == m)
    obs <- long$matches[idx]
    pred <- pp[, idx, drop = FALSE]
    pred_mean <- colMeans(pred)
    data.table(tag = tag, measure = m,
               obs_mean = round(mean(obs), 3), pred_mean = round(mean(pred_mean), 3),
               obs_var = round(var(obs), 2),
               pred_var_mean = round(mean(apply(pred, 2, var)), 2),
               obs_zero_frac = round(mean(obs == 0), 4),
               pred_zero_frac = round(mean(pred == 0), 4),
               obs_q05 = round(quantile(obs, .05), 2), obs_q50 = round(quantile(obs, .5), 2),
               obs_q95 = round(quantile(obs, .95), 2), obs_q99 = round(quantile(obs, .99), 2),
               pred_q05_mean = round(mean(apply(pred, 2, quantile, .05)), 2),
               pred_q50_mean = round(mean(apply(pred, 2, quantile, .5)), 2),
               pred_q95_mean = round(mean(apply(pred, 2, quantile, .95)), 2),
               pred_q99_mean = round(mean(apply(pred, 2, quantile, .99)), 2))
  }))
  fwrite(ppc, file.path(res_dir, paste0("ppcheck_", lab, ".csv")))
  rm(fit, pp, rate_draws, phi_draws); gc()
}
cat("\nrun", run_name, "finished\n")
