# bb_common.R -- shared helpers for the stacked beta-binomial overlap GLMM
# Sourced by the fitting / post-processing scripts.

suppressPackageStartupMessages({
  library(brms)
  library(data.table)
  library(posterior)
})

options(brms.backend = "rstan", warn = 1,
        contrasts = c("contr.sum", "contr.poly"))
rstan::rstan_options(auto_write = TRUE)

CORE_TAGS <- c("gemma4-e2b", "gemma4-e4b", "gemma4-12b", "qwen3-0.6b", "qwen3-4b",
               "qwen3-8b", "qwen3-14b", "qwen3.5-0.8b", "qwen3.5-2b",
               "qwen3.5-9b", "qwen3.6-27b", "qwen3.8-27b", "arete-27b")
MEASURES <- c("m1", "m2", "m3")

# resolve the experiment/stats_overlap_bb directory from the running script path
work_dir <- function() {
  args <- commandArgs(trailingOnly = FALSE)
  this <- sub("^--file=", "", args[grep("^--file=", args)])
  normalizePath(file.path(dirname(this), ".."))
}

data_file <- function(work) {
  normalizePath(file.path(work, "..", "stats_mixed", "data", "overlap_item.csv"))
}

bb_labeller <- function(tag) gsub("[^A-Za-z0-9]+", "_", tag)

# stack one tag's item-level overlap data to long format with counts and trials
build_long <- function(d) {
  long <- rbindlist(lapply(MEASURES, function(m) {
    data.table(measure = m,
               matches = as.integer(d[[paste0(m, "_stw")]]),
               total = as.integer(d[[paste0(m, "_stw_den")]]),
               prompt_lang = d$prompt_lang,
               item_type = d$item_type,
               probe = paste(d$item_type, d$item_idx, sep = "_"))
  }))
  long[, measure := factor(measure, levels = MEASURES)]
  long[, prompt_lang := factor(prompt_lang, levels = c("en", "zh", "ru"))]
  long[, item_type := factor(item_type, levels = c("P1", "P3", "P4"))]
  long[, probe := factor(probe)]
  long[]
}

bb_formula <- function(phi_measure = TRUE) {
  rhs_mu <- matches | trials(total) ~ measure * prompt_lang * item_type +
    (1 | probe)
  if (phi_measure) bf(rhs_mu, phi ~ measure) else bf(rhs_mu)
}

bb_priors <- function(phi_measure = TRUE) {
  pr <- c(prior(student_t(3, 0, 2.5), class = Intercept, dpar = "mu"),
          prior(normal(0, 4), class = b, dpar = "mu"),
          prior(student_t(3, 0, 1), class = sd, dpar = "mu"))
  if (phi_measure) {
    pr <- c(pr, prior(normal(4.5, 1.5), class = Intercept, dpar = "phi"),
            prior(normal(0, 2), class = b, dpar = "phi"))
  }
  pr
}

bb_ctrl <- function(adapt_delta = 0.95, max_treedepth = 12, stepsize = NULL) {
  ctrl <- list(adapt_delta = adapt_delta, max_treedepth = max_treedepth)
  if (!is.null(stepsize)) ctrl$stepsize <- stepsize
  ctrl
}

# fit (or update an existing fit with the same Stan model) one tag
bb_fit <- function(long, tag, seed, fit0 = NULL, chains = 4, iter = 2000,
                   warmup = 600, cores = 4, phi_measure = TRUE, max_td = 8,
                   stepsize = 0.1) {
  force(seed)
  if (is.null(fit0)) {
    brm(bb_formula(phi_measure), family = beta_binomial(), data = long,
        prior = bb_priors(phi_measure),
        chains = chains, iter = iter, warmup = warmup, cores = cores,
        seed = seed, control = bb_ctrl(max_treedepth = max_td, stepsize = stepsize),
        refresh = 0, silent = 2)
  } else {
    update(fit0, newdata = long, prior = bb_priors(phi_measure),
           chains = chains, iter = iter, warmup = warmup, cores = cores,
           seed = seed, control = bb_ctrl(max_treedepth = max_td, stepsize = stepsize),
           refresh = 0, silent = 2, recompile = FALSE, file = NULL)
  }
}

# sampler diagnostics: one-row data.frame
bb_diag <- function(fit, tag, elapsed = NA_real_, model = "bb_phi_measure", max_td = 8) {
  s <- fit$fit
  warm <- s@sim$warmup
  sp <- rstan::get_sampler_params(s, inc_warmup = TRUE)
  td_warm <- unlist(lapply(sp, function(x) x[seq_len(warm), "treedepth__"]))
  td_samp <- unlist(lapply(sp, function(x) x[-seq_len(warm), "treedepth__"]))
  div_w <- sum(unlist(lapply(sp, function(x) x[seq_len(warm), "divergent__"])))
  div_s <- sum(unlist(lapply(sp, function(x) x[-seq_len(warm), "divergent__"])))
  div <- div_w + div_s
  eb <- tryCatch(rstan::get_bfmi(s), error = function(e) NA_real_)
  d <- posterior::summarise_draws(posterior::as_draws_df(fit),
                                  "rhat", "ess_bulk", "ess_tail")
  data.table(tag = tag, model = model, elapsed_sec = round(elapsed, 1),
             n_chains = s@sim$chains, iter = s@sim$iter, warmup = warm,
             divergences = div, divergent_warmup = div_w, divergent_sampling = div_s,
             frac_divergent = round(div / (s@sim$chains * s@sim$iter), 5),
             max_rhat = round(max(d$rhat, na.rm = TRUE), 4),
             n_rhat_gt_1.01 = sum(d$rhat > 1.01, na.rm = TRUE),
             min_ess_bulk = round(min(d$ess_bulk, na.rm = TRUE)),
             min_ess_tail = round(min(d$ess_tail, na.rm = TRUE)),
             n_ess_bulk_lt_400 = sum(d$ess_bulk < 400, na.rm = TRUE),
             n_ess_tail_lt_400 = sum(d$ess_tail < 400, na.rm = TRUE),
             tdmean_warmup = round(mean(td_warm), 2), tdmax_warmup = max(td_warm),
             tdmean_sampling = round(mean(td_samp), 2), tdmax_sampling = max(td_samp),
             max_treedepth = max_td,
             n_td_max_sampling = sum(td_samp >= max_td),
             min_ebfmi = round(min(eb, na.rm = TRUE), 3),
             max_ebfmi = round(max(eb, na.rm = TRUE), 3),
             error = NA_character_)
}

# 36-cell design grid (measure x prompt_lang x item_type), balanced
bb_grid <- function() {
  g <- CJ(measure = factor(MEASURES, levels = MEASURES),
          prompt_lang = factor(c("en", "zh", "ru"), levels = c("en", "zh", "ru")),
          item_type = factor(c("P1", "P3", "P4"), levels = c("P1", "P3", "P4")))
  g[, total := 1L]
  g[, matches := 1L]
  g[]
}

# posterior draws of model-implied rates (proportions) on the 36-cell grid,
# fixed effects only (re_formula = NA); returns matrix draws x cells
bb_rate_draws <- function(fit, grid = bb_grid()) {
  ep <- posterior_epred(fit, newdata = as.data.frame(grid), re_formula = NA,
                        summary = FALSE)
  ep <- as.matrix(ep)
  colnames(ep) <- paste(grid$measure, grid$prompt_lang, grid$item_type, sep = "|")
  ep
}

# posterior draws of phi (precision) for each measure
bb_phi_draws <- function(fit, grid = bb_grid()) {
  lp <- posterior_linpred(fit, newdata = as.data.frame(grid), dpar = "phi",
                          re_formula = NA, transform = TRUE, summary = FALSE)
  lp <- as.matrix(lp)
  colnames(lp) <- paste(grid$measure, grid$prompt_lang, grid$item_type, sep = "|")
  lp
}

# observed cell rates and counts (sum matches / sum totals), design-weighted
obs_cell_rates <- function(long) {
  long[, .(matches = sum(matches), total = sum(total), n = .N),
       by = .(measure, prompt_lang, item_type)][
         , rate := matches / total][]
}
