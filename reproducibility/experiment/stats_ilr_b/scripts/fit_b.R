# -*- coding: utf-8 -*-
# MODEL B: simplified multivariate-response LMM for the four ILR coordinates.
#
#   bf(mvbind(z1, z2, z3, z4) ~ prompt_lang * lens_lang * item_type + (1 | probe))
#     + set_rescor(TRUE)
#   family = gaussian()
#
# Difference from model A (experiment/stats_ilr/scripts/fit_brms_mv.R):
#   * `(1 | probe)` instead of `(1 | p | probe)` -- brms fits FOUR SEPARATE random
#     intercepts (one per ILR coordinate), with no cross-coordinate random-effect
#     correlations (no `cor_probe` parameters, verified from the generated Stan code
#     in results/mvb_formula_verification.txt).
#   * residual correlations across the four coordinates are KEPT (set_rescor TRUE).
#   * identical fixed-effect structure, sum-to-zero contrasts, sampler settings, seed.
#
# Parameters are passed through environment variables:
#   ILRB_TAG, ILRB_CHAINS, ILRB_ITER, ILRB_WARMUP, ILRB_CORES, ILRB_SEED,
#   ILRB_OUT, ILRB_DATA_FILE, ILRB_ADAPT_DELTA, ILRB_MAX_TREEDEPTH
#
# Output: <ILRB_OUT>/mvb_fit_<tag>.rds        (brmsfit object)
#         <ILRB_OUT>/mvb_fitinfo_<tag>.txt    (timing, sampler warnings)
#         <ILRB_OUT>/mvb_recheck_<tag>.txt    (random-effect structure actually fitted
#                                              + top under-mixed parameters)

suppressMessages({
  library(brms)
  library(posterior)
})

tag     <- Sys.getenv('ILRB_TAG')
data_file <- Sys.getenv('ILRB_DATA_FILE')
chains  <- as.integer(Sys.getenv('ILRB_CHAINS', '4'))
iter    <- as.integer(Sys.getenv('ILRB_ITER', '2000'))
warmup  <- as.integer(Sys.getenv('ILRB_WARMUP', as.character(floor(iter / 2))))
cores   <- as.integer(Sys.getenv('ILRB_CORES', '4'))
seed    <- as.integer(Sys.getenv('ILRB_SEED', '20261124'))
outdir  <- Sys.getenv('ILRB_OUT', file.path('experiment', 'stats_ilr_b', 'results'))
adapt_delta <- as.numeric(Sys.getenv('ILRB_ADAPT_DELTA', '0.95'))
max_treedepth <- as.integer(Sys.getenv('ILRB_MAX_TREEDEPTH', '12'))
dir.create(outdir, showWarnings = FALSE, recursive = TRUE)

stopifnot(nzchar(tag), nzchar(data_file), file.exists(data_file))
d <- read.csv(data_file, stringsAsFactors = FALSE)
stopifnot(nrow(d) == 2700L)
d$probe       <- factor(d$item_key)
d$prompt_lang <- factor(d$prompt_lang, levels = c('en', 'zh', 'ru'))
d$lens_lang   <- factor(d$lens_lang,   levels = c('en', 'zh', 'ru'))
d$item_type   <- factor(d$item_type,   levels = c('P1', 'P3', 'P4'))
contrasts(d$prompt_lang) <- contr.sum(3)
contrasts(d$lens_lang)   <- contr.sum(3)
contrasts(d$item_type)   <- contr.sum(3)

form <- bf(mvbind(z1, z2, z3, z4) ~ prompt_lang * lens_lang * item_type +
             (1 | probe)) + set_rescor(TRUE)

cat('MODEL B tag:', tag, ' rows:', nrow(d), ' probes:', nlevels(d$probe),
    ' chains:', chains, ' iter:', iter, ' warmup:', warmup, ' cores:', cores, '\n')
cat('formula:', paste(deparse(form), collapse = ' '), '\n')
cat('adapt_delta:', adapt_delta, ' max_treedepth:', max_treedepth, '\n')

t0 <- Sys.time()
invisible(warnings())   # clear pre-fit (package-load) warnings
m <- brm(form,
         data = d,
         family = gaussian(),
         chains = chains, iter = iter, warmup = warmup,
         cores = cores, seed = seed,
         control = list(adapt_delta = adapt_delta, max_treedepth = max_treedepth),
         backend = 'rstan', silent = 2, refresh = 0)
sampler_warnings <- names(warnings())
elapsed <- as.numeric(difftime(Sys.time(), t0, units = 'secs'))
cat('fit wall secs:', round(elapsed, 1), '\n')

saveRDS(m, file.path(outdir, paste0('mvb_fit_', tag, '.rds')))

## ---- diagnostics ---------------------------------------------------------
r  <- brms::rhat(m)          # named numeric, all posterior variables
nr <- brms::neff_ratio(m)
np <- brms::nuts_params(m)
div <- sum(np$Value[np$Parameter == 'divergent__'])
td  <- max(np$Value[np$Parameter == 'treedepth__'])
bfmi <- tryCatch(brms::bfmi(m), error = function(e) NULL)
sf <- summary(m)$fixed
vars <- brms::variables(m)

sd_vars  <- grep('^sd_', vars, value = TRUE)
cor_vars <- grep('^cor_', vars, value = TRUE)
rescor_vars <- grep('^rescor__', vars, value = TRUE)
re_vars  <- grep('^r_', vars, value = TRUE)
cat('sd params:', paste(sd_vars, collapse = ', '), '\n')
cat('cor params:', if (length(cor_vars)) paste(cor_vars, collapse = ', ') else 'NONE', '\n')

worst <- order(r, decreasing = TRUE)[seq_len(min(10, length(r)))]
worst_txt <- paste0(names(r)[worst], '=', round(r[worst], 4))

info <- c(
  paste('tag:', tag),
  paste('model: B (independent random intercepts per ILR coordinate)'),
  paste('formula:', paste(deparse(form), collapse = ' ')),
  paste('data:', data_file, 'rows:', nrow(d), 'probes:', nlevels(d$probe)),
  paste('family: gaussian(); contrasts: contr.sum(3) for prompt_lang, lens_lang, item_type'),
  paste('chains:', chains, 'iter:', iter, 'warmup:', warmup, 'cores:', cores, 'seed:', seed),
  paste('adapt_delta:', adapt_delta, 'max_treedepth:', max_treedepth, 'prior: brms defaults'),
  paste('fit_wall_secs:', round(elapsed, 1)),
  paste('n_draws:', nrow(as.matrix(m))),
  paste('n_params_rhat:', length(r)),
  paste('max_rhat:', max(r, na.rm = TRUE)),
  paste('max_rhat_fixed:', max(sf$Rhat, na.rm = TRUE)),
  paste('min_bulk_ess_fixed:', min(sf$Bulk_ESS, na.rm = TRUE)),
  paste('min_tail_ess_fixed:', min(sf$Tail_ESS, na.rm = TRUE)),
  paste('min_neff_ratio:', min(nr, na.rm = TRUE)),
  paste('divergent:', div),
  paste('max_treedepth:', td),
  paste('bfmi:', if (is.null(bfmi)) NA else paste(round(bfmi, 3), collapse = ',')),
  paste('sd_params:', paste(sd_vars, collapse = ' | ')),
  paste('cor_params:', if (length(cor_vars)) paste(cor_vars, collapse = ' | ') else 'NONE'),
  paste('rescor_params:', paste(rescor_vars, collapse = ' | ')),
  paste('worst_rhat_params:', paste(worst_txt, collapse = ', ')),
  paste('warnings:', paste(sampler_warnings, collapse = ' | '))
)
writeLines(info, file.path(outdir, paste0('mvb_fitinfo_', tag, '.txt')))

## ---- structure + convergence check file ----------------------------------
recheck <- c(
  paste('tag:', tag),
  paste('re_structure_fitted: (1 | probe) in mvbind model (independent per coordinate)'),
  paste('n_sd_params:', length(sd_vars)),
  paste('sd_params:', paste(sd_vars, collapse = ' | ')),
  paste('n_cor_params:', length(cor_vars)),
  paste('cor_params:', if (length(cor_vars)) paste(cor_vars, collapse = ' | ') else 'NONE'),
  paste('n_rescor_params:', length(rescor_vars)),
  paste('rescor_params:', paste(rescor_vars, collapse = ' | ')),
  paste('n_re_vector_params:', length(re_vars)),
  paste('re_vector_param_examples:', paste(head(re_vars, 8), collapse = ' | ')),
  paste('summary_random_rownames:',
        paste(rownames(summary(m)$random$probe), collapse = ' | ')),
  paste('max_rhat_all:', max(r, na.rm = TRUE)),
  paste('max_rhat_fixed:', max(sf$Rhat, na.rm = TRUE)),
  paste('min_neff_ratio_all:', min(nr, na.rm = TRUE)),
  paste('divergences:', div),
  paste('top10_worst_rhat:', paste(worst_txt, collapse = ', '))
)
writeLines(recheck, file.path(outdir, paste0('mvb_recheck_', tag, '.txt')))
cat(paste(info, collapse = '\n'), '\n')
