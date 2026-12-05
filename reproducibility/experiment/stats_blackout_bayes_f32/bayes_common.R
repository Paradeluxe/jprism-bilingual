# Shared setup and post-processing helpers for the Bayesian full binomial GLMM
# of pool blackout (experiment/stats_blackout_bayes/).
#
# Environment required by the task:
#   R 4.4.1, brms 2.23.0, rstan 2.32.7, Rtools45 at E:\R\rtools45
#   RTOOLS45_HOME=E:\R\rtools45
#   PATH prepended with E:\R\rtools45\usr\bin;
#                       E:\R\rtools45\x86_64-w64-mingw32.static.posix\bin
#
# Model (brms 2.23 requires the trials() syntax instead of cbind()):
#   n_dark | trials(n_layers) ~ prompt_lang * lens_lang * item_type
#     + (1 + prompt_lang + lens_lang | probe)
#   family = binomial(), priors normal(0,1.5) on class b and exponential(1) on sd.
#
# Post-processing works entirely on posterior cell-level linear predictors for
# the 27 prompt x lens x family cells (population level, re_formula = NA):
# every reported contrast is a linear functional (weight vector) on the cell
# logits, so it is a proper posterior draw.  With equal weights over the cells
# this reproduces emmeans-style marginal/simple effects on the logit scale;
# probability-scale (percentage point) versions are computed from plogis() of
# the same draws.  Posterior probability of direction is max(P(>0), P(<0)).

TAGS <- c("gemma4-e2b", "gemma4-e4b", "gemma4-12b",
          "qwen3-0.6b", "qwen3-4b", "qwen3-8b", "qwen3-14b",
          "qwen3.5-0.8b", "qwen3.5-2b", "qwen3.5-9b",
          "qwen3.6-27b", "qwen3.8-27b", "arete-27b")
LEVELS   <- c("en", "zh", "ru")
FAMILIES <- c("P1", "P3", "P4")

# directory of the calling script (all scripts live in this folder)
script_dir <- function() {
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f)) dirname(normalizePath(f)) else getwd()
}
HERE <- script_dir()
DATA <- normalizePath(file.path(HERE, "..", "stats_mixed", "data", "item_level_core.csv"))
ROOT <- normalizePath(file.path(HERE, "..", "stats_mixed"))
OUT  <- HERE

FORM_STRING <- paste(
  "n_dark | trials(n_layers) ~ prompt_lang * lens_lang * item_type",
  "+ (1 + prompt_lang + lens_lang | probe)")

PRIOR_MAIN <- function() list(b_sd = 1.5)
PRIOR_LABEL <- function(b_sd) paste0("normal(0,", b_sd, ")_on_b; exponential(1)_on_sd")

bayes_setup <- function(cores = 4) {
  Sys.setenv(RTOOLS45_HOME = "E:/R/rtools45")
  old <- Sys.getenv("PATH")
  Sys.setenv(PATH = paste("E:/R/rtools45/usr/bin",
                          "E:/R/rtools45/x86_64-w64-mingw32.static.posix/bin",
                          old, sep = ";"))
  suppressWarnings(suppressPackageStartupMessages({
    library(brms); library(rstan); library(posterior); library(bayesplot)
  }))
  rstan::rstan_options(auto_write = TRUE)
  options(mc.cores = cores)
  invisible(NULL)
}

prep_tag <- function(tag) {
  d <- read.csv(DATA, stringsAsFactors = FALSE)
  d <- d[d$tag == tag, ]
  d$prompt_lang <- factor(d$prompt_lang, levels = LEVELS)
  d$lens_lang   <- factor(d$lens_lang,   levels = LEVELS)
  d$item_type   <- factor(d$item_type,   levels = FAMILIES)
  d$n_dark  <- as.integer(round(d$pool_blackout * d$n_layers))
  d$n_light <- d$n_layers - d$n_dark
  d$probe   <- d$item_key
  stopifnot(all(d$n_dark >= 0), all(d$n_light >= 0))
  d
}

make_priors <- function(b_sd = 1.5) {
  # prior_string() forces b_sd to be evaluated now; prior(normal(0, b_sd)) would
  # put the symbol b_sd into the generated Stan code and fail to compile.
  c(brms::prior_string(paste0("normal(0,", b_sd, ")"), class = "b"),
    brms::prior_string("exponential(1)", class = "sd"))
}

# Fit one tag.  If update_from is supplied, reuse its compiled Stan model with
# update(newdata = ...) (much faster than recompiling); fall back to brm().
fit_bayes <- function(d, tag, b_sd = 1.5, seed = 20261124, iter = 2000, chains = 4,
                      adapt_delta = 0.95, max_treedepth = 12, update_from = NULL,
                      refresh = 0) {
  priors <- make_priors(b_sd)
  ctrl <- list(adapt_delta = adapt_delta, max_treedepth = max_treedepth)
  t0 <- Sys.time()
  warns <- character(0)
  fit <- NULL
  if (!is.null(update_from)) {
    fit <- tryCatch(
      withCallingHandlers(
        update(update_from, newdata = d, seed = seed, iter = iter,
               warmup = floor(iter / 2), chains = chains, cores = chains,
               control = ctrl, refresh = refresh, silent = TRUE),
        warning = function(w) { warns <<- c(warns, conditionMessage(w)); invokeRestart("muffleWarning") }),
      error = function(e) { warns <<- c(warns, paste("update error:", conditionMessage(e))); NULL })
  }
  if (is.null(fit)) {
    fit <- tryCatch(
      withCallingHandlers(
        brms::brm(formula = as.formula(FORM_STRING), data = d, family = binomial(),
                  prior = priors, chains = chains, iter = iter,
                  warmup = floor(iter / 2), seed = seed, cores = chains,
                  control = ctrl, refresh = refresh, silent = TRUE,
                  backend = "rstan"),
        warning = function(w) { warns <<- c(warns, conditionMessage(w)); invokeRestart("muffleWarning") }),
      error = function(e) { warns <<- c(warns, paste("brm error:", conditionMessage(e))); NULL })
  }
  secs <- round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 1)
  list(fit = fit, seconds = secs, warnings = unique(warns),
       prior_label = PRIOR_LABEL(b_sd))
}

# --------------------------- cell grid and posterior ------------------------
cell_grid <- function() {
  g <- expand.grid(prompt_lang = factor(LEVELS, levels = LEVELS),
                   lens_lang   = factor(LEVELS, levels = LEVELS),
                   item_type   = factor(FAMILIES, levels = FAMILIES),
                   KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE)
  g$prompt_lang <- factor(g$prompt_lang, levels = LEVELS)
  g$lens_lang   <- factor(g$lens_lang,   levels = LEVELS)
  g$item_type   <- factor(g$item_type,   levels = FAMILIES)
  g$cell <- paste(g$prompt_lang, g$lens_lang, g$item_type, sep = "|")
  # brms validate_newdata() requires the response variables to be present in
  # newdata even for posterior_linpred();values do not affect the design matrix.
  g$n_dark <- 0L
  g$n_layers <- 1L
  g
}

# posterior draws (draws x 27) of the population-level linear predictor
cell_logit_draws <- function(fit, grid = cell_grid()) {
  lp <- brms::posterior_linpred(fit, newdata = grid, re_formula = NA,
                                transform = FALSE, summary = FALSE)
  lp <- as.matrix(lp)
  colnames(lp) <- grid$cell
  lp
}

# empirical blackout rate per cell (n_dark sum / n_layers sum)
empirical_cells <- function(d, grid = cell_grid()) {
  d$cell <- paste(d$prompt_lang, d$lens_lang, d$item_type, sep = "|")
  agg <- aggregate(cbind(n_dark, n_layers) ~ cell, data = d, FUN = sum)
  agg$empirical_rate <- agg$n_dark / agg$n_layers
  m <- merge(grid[, c("cell", "prompt_lang", "lens_lang", "item_type")], agg,
             by = "cell", all.x = TRUE)
  m$prompt_lang <- as.character(m$prompt_lang)
  m$lens_lang   <- as.character(m$lens_lang)
  m$item_type   <- as.character(m$item_type)
  m
}

# --------------------------- contrast machinery -----------------------------
# Build a weight vector over the 27 grid cells for a named contrast.
# Sign convention: positive = first level minus second (e.g. en - zh).
vmarg <- function(grid, factor_name, level) {
  w <- numeric(nrow(grid))
  sel <- grid[[factor_name]] == level
  w[sel] <- 1 / sum(sel)
  w
}

contrast_weights <- function(grid) {
  rows <- list()
  add <- function(family, label, w) {
    rows[[length(rows) + 1]] <<- list(family = family, label = label, w = w)
    invisible(NULL)
  }
  # marginal effects
  for (fac in c("prompt_lang", "lens_lang", "item_type")) {
    lev <- levels(grid[[fac]])
    for (i in 1:(length(lev) - 1)) for (j in (i + 1):length(lev)) {
      lab <- paste(lev[i], "-", lev[j])
      add(paste0("marginal_", fac), lab,
          vmarg(grid, fac, lev[i]) - vmarg(grid, fac, lev[j]))
    }
  }
  # simple effects
  for (lens in LEVELS) for (i in 1:2) for (j in (i + 1):3) {
    lab <- paste(LEVELS[i], "-", LEVELS[j])
    w <- numeric(nrow(grid))
    sel_i <- grid$lens_lang == lens & grid$prompt_lang == LEVELS[i]
    sel_j <- grid$lens_lang == lens & grid$prompt_lang == LEVELS[j]
    w[sel_i] <- 1 / sum(sel_i); w[sel_j] <- -1 / sum(sel_j)
    add("prompt_within_lens", paste0(lab, " @ lens=", lens), w)
  }
  for (prompt in LEVELS) for (i in 1:2) for (j in (i + 1):3) {
    lab <- paste(LEVELS[i], "-", LEVELS[j])
    w <- numeric(nrow(grid))
    sel_i <- grid$prompt_lang == prompt & grid$lens_lang == LEVELS[i]
    sel_j <- grid$prompt_lang == prompt & grid$lens_lang == LEVELS[j]
    w[sel_i] <- 1 / sum(sel_i); w[sel_j] <- -1 / sum(sel_j)
    add("lens_within_prompt", paste0(lab, " @ prompt=", prompt), w)
  }
  for (fam in FAMILIES) for (i in 1:2) for (j in (i + 1):3) {
    lab <- paste(LEVELS[i], "-", LEVELS[j])
    w <- numeric(nrow(grid))
    sel_i <- grid$item_type == fam & grid$prompt_lang == LEVELS[i]
    sel_j <- grid$item_type == fam & grid$prompt_lang == LEVELS[j]
    w[sel_i] <- 1 / sum(sel_i); w[sel_j] <- -1 / sum(sel_j)
    add("prompt_within_family", paste0(lab, " @ family=", fam), w)
  }
  for (fam in FAMILIES) for (i in 1:2) for (j in (i + 1):3) {
    lab <- paste(LEVELS[i], "-", LEVELS[j])
    w <- numeric(nrow(grid))
    sel_i <- grid$item_type == fam & grid$lens_lang == LEVELS[i]
    sel_j <- grid$item_type == fam & grid$lens_lang == LEVELS[j]
    w[sel_i] <- 1 / sum(sel_i); w[sel_j] <- -1 / sum(sel_j)
    add("lens_within_family", paste0(lab, " @ family=", fam), w)
  }
  # two-way interaction contrasts: (prompt diff at lens a) - (prompt diff at lens b)
  for (i in 1:2) for (j in (i + 1):3) {
    plab <- paste(LEVELS[i], "-", LEVELS[j])
    for (a in 1:2) for (b in (a + 1):3) {
      la <- LEVELS[a]; lb <- LEVELS[b]
      w <- numeric(nrow(grid))
      wi <- numeric(nrow(grid)); wj <- numeric(nrow(grid))
      # prompt contrast at lens la (avg over family)
      si <- grid$lens_lang == la & grid$prompt_lang == LEVELS[i]
      sj <- grid$lens_lang == la & grid$prompt_lang == LEVELS[j]
      wi[si] <- 1 / sum(si); wi[sj] <- -1 / sum(sj)
      # prompt contrast at lens lb
      ti <- grid$lens_lang == lb & grid$prompt_lang == LEVELS[i]
      tj <- grid$lens_lang == lb & grid$prompt_lang == LEVELS[j]
      wj[ti] <- 1 / sum(ti); wj[tj] <- -1 / sum(tj)
      add("interaction_prompt_lens", paste0("(", plab, ")@lens=", la,
                                            " - (", plab, ")@lens=", lb),
          wi - wj)
    }
  }
  for (i in 1:2) for (j in (i + 1):3) {
    plab <- paste(LEVELS[i], "-", LEVELS[j])
    for (a in 1:2) for (b in (a + 1):3) {
      fa <- FAMILIES[a]; fb <- FAMILIES[b]
      wi <- numeric(nrow(grid)); wj <- numeric(nrow(grid))
      si <- grid$item_type == fa & grid$prompt_lang == LEVELS[i]
      sj <- grid$item_type == fa & grid$prompt_lang == LEVELS[j]
      wi[si] <- 1 / sum(si); wi[sj] <- -1 / sum(sj)
      ti <- grid$item_type == fb & grid$prompt_lang == LEVELS[i]
      tj <- grid$item_type == fb & grid$prompt_lang == LEVELS[j]
      wj[ti] <- 1 / sum(ti); wj[tj] <- -1 / sum(tj)
      add("interaction_prompt_family", paste0("(", plab, ")@family=", fa,
                                              " - (", plab, ")@family=", fb),
          wi - wj)
    }
  }
  for (i in 1:2) for (j in (i + 1):3) {
    llab <- paste(LEVELS[i], "-", LEVELS[j])
    for (a in 1:2) for (b in (a + 1):3) {
      fa <- FAMILIES[a]; fb <- FAMILIES[b]
      wi <- numeric(nrow(grid)); wj <- numeric(nrow(grid))
      si <- grid$item_type == fa & grid$lens_lang == LEVELS[i]
      sj <- grid$item_type == fa & grid$lens_lang == LEVELS[j]
      wi[si] <- 1 / sum(si); wi[sj] <- -1 / sum(sj)
      ti <- grid$item_type == fb & grid$lens_lang == LEVELS[i]
      tj <- grid$item_type == fb & grid$lens_lang == LEVELS[j]
      wj[ti] <- 1 / sum(ti); wj[tj] <- -1 / sum(tj)
      add("interaction_lens_family", paste0("(", llab, ")@family=", fa,
                                            " - (", llab, ")@family=", fb),
          wi - wj)
    }
  }
  # three-way interaction: change in prompt x lens difference across families
  for (i in 1:2) for (j in (i + 1):3) {
    plab <- paste(LEVELS[i], "-", LEVELS[j])
    for (a in 1:2) for (b in (a + 1):3) {
      la <- LEVELS[a]; lb <- LEVELS[b]
      for (fa in 1:2) for (fb in (fa + 1):3) {
        f1 <- FAMILIES[fa]; f2 <- FAMILIES[fb]
        cell <- function(p, l, f) paste(p, l, f, sep = "|")
        w <- numeric(nrow(grid))
        w[grid$cell == cell(LEVELS[i], la, f1)] <- 1
        w[grid$cell == cell(LEVELS[j], la, f1)] <- -1
        w[grid$cell == cell(LEVELS[i], lb, f1)] <- -1
        w[grid$cell == cell(LEVELS[j], lb, f1)] <- 1
        w[grid$cell == cell(LEVELS[i], la, f2)] <- -1
        w[grid$cell == cell(LEVELS[j], la, f2)] <- 1
        w[grid$cell == cell(LEVELS[i], lb, f2)] <- 1
        w[grid$cell == cell(LEVELS[j], lb, f2)] <- -1
        add("interaction_three_way",
            paste0("[(prompt ", plab, ") x (lens ", LEVELS[a], "-", LEVELS[b],
                   ")] family ", f1, " - ", f2), w)
      }
    }
  }
  W <- do.call(rbind, lapply(rows, `[[`, "w"))
  meta <- data.frame(
    contrast_family = vapply(rows, `[[`, "", "family"),
    contrast = vapply(rows, `[[`, "", "label"),
    stringsAsFactors = FALSE)
  list(meta = meta, W = W)
}

# summarise posterior draws: logit-scale contrasts and percentage-point contrasts
summarise_contrasts <- function(logit_draws, grid, contrast_list) {
  W <- contrast_list$W
  pp <- plogis(logit_draws)
  out <- vector("list", nrow(contrast_list$meta))
  for (k in seq_len(nrow(contrast_list$meta))) {
    w <- W[k, ]
    dl <- as.numeric(logit_draws %*% w)
    dp <- as.numeric(pp %*% w)
    ql <- quantile(dl, c(0.025, 0.975), na.rm = TRUE)
    qp <- quantile(dp, c(0.025, 0.975), na.rm = TRUE)
    out[[k]] <- data.frame(
      contrast_family = contrast_list$meta$contrast_family[k],
      contrast = contrast_list$meta$contrast[k],
      est_logit_median = median(dl), est_logit_mean = mean(dl),
      logit_lwr = ql[1], logit_upr = ql[2],
      OR_median = exp(median(dl)), OR_lwr = exp(ql[1]), OR_upr = exp(ql[2]),
      pp_diff_median = 100 * median(dp), pp_diff_lwr = 100 * qp[1],
      pp_diff_upr = 100 * qp[2],
      p_pos = mean(dp > 0), p_neg = mean(dp < 0),
      pd = max(mean(dp > 0), mean(dp < 0)),
      CrI95_excludes_0 = (ql[1] > 0 | ql[2] < 0),
      n_draws = length(dl), stringsAsFactors = FALSE)
  }
  do.call(rbind, out)
}

# summarise posterior cell probabilities and marginal rates
summarise_cells <- function(logit_draws, grid, d) {
  pp <- plogis(logit_draws)
  emp <- empirical_cells(d, grid)
  cells <- data.frame(
    cell = colnames(logit_draws),
    prompt_lang = as.character(grid$prompt_lang),
    lens_lang = as.character(grid$lens_lang),
    item_type = as.character(grid$item_type),
    stringsAsFactors = FALSE)
  cells$empirical_rate <- emp$empirical_rate[match(cells$cell, emp$cell)]
  med <- apply(pp, 2, median); lo <- apply(pp, 2, quantile, 0.025)
  hi <- apply(pp, 2, quantile, 0.975); mn <- apply(pp, 2, mean)
  cells$pp <- 100 * med; cells$pp_mean <- 100 * mn
  cells$pp_lwr <- 100 * lo; cells$pp_upr <- 100 * hi
  cells$empirical_pp <- 100 * cells$empirical_rate
  marg <- list()
  for (fac in c("prompt_lang", "lens_lang", "item_type")) {
    lev <- levels(grid[[fac]])
    for (lv in lev) {
      sel <- grid[[fac]] == lv
      dm <- as.numeric(rowMeans(pp[, sel, drop = FALSE]))
      q <- quantile(dm, c(0.025, 0.975))
      emp_sel <- cells[[fac]] == lv
      marg[[length(marg) + 1]] <- data.frame(
        factor = fac, level = lv, pp = 100 * median(dm), pp_mean = 100 * mean(dm),
        lwr = 100 * q[1], upr = 100 * q[2],
        empirical_pp = mean(cells$empirical_pp[emp_sel]),
        stringsAsFactors = FALSE)
    }
  }
  list(cells = cells, marginal = do.call(rbind, marg))
}

# --------------------------- diagnostics -----------------------------------
fit_diagnostics <- function(fit, tag, seconds, seed, b_sd, random_term = "1+prompt+lens|probe",
                            warnings = character(0)) {
  sf <- summary(fit)
  fixed <- sf$fixed
  rnd <- if (!is.null(sf$random)) sf$random else NULL
  draws <- posterior::as_draws_df(fit)
  dsum <- posterior::summarise_draws(draws, "rhat", "ess_bulk", "ess_tail")
  np <- bayesplot::nuts_params(fit)
  div <- if ("divergent__" %in% np$Parameter) sum(np$Value[np$Parameter == "divergent__"]) else NA
  td  <- if ("treedepth__" %in% np$Parameter) max(np$Value[np$Parameter == "treedepth__"]) else NA
  accept <- if ("accept_stat__" %in% np$Parameter) mean(np$Value[np$Parameter == "accept_stat__"]) else NA
  data.frame(
    tag = tag, model = "full_fixed_saturated", random_term = random_term,
    prior = PRIOR_LABEL(b_sd), seed = seed,
    n_obs = nobs(fit), n_probes = length(unique(fit$data$probe)),
    chains = fit$fit@sim$chains, iter = fit$fit@sim$iter,
    warmup = fit$fit@sim$warmup, adapt_delta = 0.95,
    seconds = seconds,
    divergences = div, max_treedepth = td, mean_accept_stat = accept,
    rhat_max_fixed = max(fixed$Rhat, na.rm = TRUE),
    rhat_max_all = max(dsum$rhat, na.rm = TRUE),
    n_rhat_gt_1.01 = sum(dsum$rhat > 1.01, na.rm = TRUE),
    ess_bulk_min = min(dsum$ess_bulk, na.rm = TRUE),
    ess_tail_min = min(dsum$ess_tail, na.rm = TRUE),
    n_ess_bulk_lt_400 = sum(dsum$ess_bulk < 400, na.rm = TRUE),
    warnings = paste(warnings, collapse = " | "),
    stringsAsFactors = FALSE)
}

fixed_effects_table <- function(fit, tag) {
  sf <- summary(fit)
  f <- as.data.frame(sf$fixed)
  f$term <- rownames(f)
  f$tag <- tag
  f[, c("tag", "term", "Estimate", "Est.Error", "l-95% CI", "u-95% CI",
        "Rhat", "Bulk_ESS", "Tail_ESS")]
}

random_effects_table <- function(fit, tag) {
  sf <- summary(fit)
  rows <- list()
  for (nm in names(sf$random)) {
    r <- as.data.frame(sf$random[[nm]])
    r$parameter <- rownames(r)
    r$group <- nm
    r$tag <- tag
    r$class <- sub("\\(.*$", "", r$parameter)
    rows[[length(rows) + 1]] <- r[, c("tag", "group", "class", "parameter", "Estimate",
                                      "Est.Error", "l-95% CI", "u-95% CI",
                                      "Rhat", "Bulk_ESS", "Tail_ESS")]
  }
  do.call(rbind, rows)
}

append_csv <- function(df, path) {
  if (is.null(df) || !nrow(df)) return(invisible(NULL))
  ex <- file.exists(path)
  write.table(df, path, sep = ",", row.names = FALSE, col.names = !ex,
              append = ex, na = "", qmethod = "double")
  invisible(NULL)
}

session_lines <- function() {
  c(paste("R:", R.version.string),
    paste("brms:", as.character(packageVersion("brms"))),
    paste("rstan:", as.character(packageVersion("rstan"))),
    paste("StanHeaders:", as.character(packageVersion("StanHeaders"))),
    paste("posterior:", as.character(packageVersion("posterior"))),
    paste("bayesplot:", as.character(packageVersion("bayesplot"))),
    paste("RTOOLS45_HOME:", Sys.getenv("RTOOLS45_HOME")),
    paste("make:", Sys.which("make")),
    paste("g++:", Sys.which("g++")),
    capture.output(sessionInfo()))
}
