# -*- coding: utf-8 -*-
# Arete-27B multivariate ILR model for the two-model language-share comparison.
#
# Identical model specification / sampler settings to the existing
# experiment/stats_ilr/scripts/fit_brms_mv.R fits (in particular qwen3.8-27b):
#   bf(mvbind(z1, z2, z3, z4) ~ prompt_lang * lens_lang * item_type + (1 | p | probe))
#     + set_rescor(TRUE), family = gaussian()
#   4 chains x 2000 iter (1000 warmup), adapt_delta = 0.95, max_treedepth = 12,
#   seed 20261124, default brms priors; contr.sum(3) for all three factors.
#
# Environment variables (defaults point at experiment/stats_modelpref):
#   ILR_TAG, ILR_CHAINS, ILR_ITER, ILR_WARMUP, ILR_CORES, ILR_SEED, ILR_OUT,
#   ILR_DATA, ILR_ADAPT_DELTA, ILR_MAX_TREEDEPTH, ILR_PRIOR_LKJ
#
# Output: <ILR_OUT>/mv_fit_<tag>.rds, <ILR_OUT>/mv_fitinfo_<tag>.txt

suppressMessages({
  library(brms)
  library(posterior)
})

tag    <- Sys.getenv('ILR_TAG')
chains <- as.integer(Sys.getenv('ILR_CHAINS', '4'))
iter   <- as.integer(Sys.getenv('ILR_ITER', '2000'))
warmup <- as.integer(Sys.getenv('ILR_WARMUP', as.character(floor(iter / 2))))
cores  <- as.integer(Sys.getenv('ILR_CORES', '4'))
seed   <- as.integer(Sys.getenv('ILR_SEED', '20261124'))
outdir <- Sys.getenv('ILR_OUT', file.path('experiment', 'stats_modelpref', 'results'))
datadir <- Sys.getenv('ILR_DATA', file.path('experiment', 'stats_modelpref', 'data'))
adapt_delta <- as.numeric(Sys.getenv('ILR_ADAPT_DELTA', '0.95'))
max_treedepth <- as.integer(Sys.getenv('ILR_MAX_TREEDEPTH', '12'))
prior_lkj <- Sys.getenv('ILR_PRIOR_LKJ', '')
dir.create(outdir, showWarnings = FALSE, recursive = TRUE)

stopifnot(nzchar(tag))
infile <- file.path(datadir, paste0('ilr_items_', tag, '.csv'))
d <- read.csv(infile, stringsAsFactors = FALSE)
stopifnot(nrow(d) == 2700L)
d$probe       <- factor(d$item_key)
d$prompt_lang <- factor(d$prompt_lang, levels = c('en', 'zh', 'ru'))
d$lens_lang   <- factor(d$lens_lang,   levels = c('en', 'zh', 'ru'))
d$item_type   <- factor(d$item_type,   levels = c('P1', 'P3', 'P4'))
contrasts(d$prompt_lang) <- contr.sum(3)
contrasts(d$lens_lang)   <- contr.sum(3)
contrasts(d$item_type)   <- contr.sum(3)

form <- bf(mvbind(z1, z2, z3, z4) ~ prompt_lang * lens_lang * item_type +
             (1 | p | probe)) + set_rescor(TRUE)

cat('tag:', tag, ' rows:', nrow(d), ' probes:', nlevels(d$probe),
    ' chains:', chains, ' iter:', iter, ' warmup:', warmup, ' cores:', cores, '\n')
prior_obj <- NULL
if (nzchar(prior_lkj)) {
  prior_obj <- set_prior(paste0('lkj(', prior_lkj, ')'), class = 'cor', group = 'probe')
  cat('custom prior: lkj(', prior_lkj, ') on probe correlations\n')
}
cat('adapt_delta:', adapt_delta, ' max_treedepth:', max_treedepth, '\n')
cat('data:', infile, '\n')
cat('outdir:', outdir, '\n')

t0 <- Sys.time()
m <- brm(form,
         data = d,
         family = gaussian(),
         prior = prior_obj,
         chains = chains, iter = iter, warmup = warmup,
         cores = cores, seed = seed,
         control = list(adapt_delta = adapt_delta, max_treedepth = max_treedepth),
         backend = 'rstan', silent = 2, refresh = 0)
elapsed <- as.numeric(difftime(Sys.time(), t0, units = 'secs'))
cat('fit wall secs:', round(elapsed, 1), '\n')

saveRDS(m, file.path(outdir, paste0('mv_fit_', tag, '.rds')))

r <- brms::rhat(m)
nr <- brms::neff_ratio(m)
np <- brms::nuts_params(m)
div <- sum(np$Value[np$Parameter == 'divergent__'])
td  <- max(np$Value[np$Parameter == 'treedepth__'])
bfmi <- tryCatch(brms::bfmi(m), error = function(e) NULL)
sf <- summary(m)$fixed
info <- c(
  paste('tag:', tag),
  paste('formula: mvbind(z1,z2,z3,z4) ~ prompt_lang * lens_lang * item_type + (1 | p | probe) + set_rescor(TRUE)'),
  paste('family: gaussian(); contrasts: contr.sum(3) for prompt_lang, lens_lang, item_type'),
  paste('data:', infile),
  paste('chains:', chains, 'iter:', iter, 'warmup:', warmup, 'cores:', cores, 'seed:', seed),
  paste('adapt_delta:', adapt_delta, 'max_treedepth:', max_treedepth),
  paste('prior_lkj_probe:', if (nzchar(prior_lkj)) prior_lkj else 'default lkj(1)'),
  paste('fit_wall_secs:', round(elapsed, 1)),
  paste('max_rhat:', max(r, na.rm = TRUE)),
  paste('max_rhat_fixed:', max(sf$Rhat, na.rm = TRUE)),
  paste('min_bulk_ess_fixed:', min(sf$Bulk_ESS, na.rm = TRUE)),
  paste('min_tail_ess_fixed:', min(sf$Tail_ESS, na.rm = TRUE)),
  paste('n_params_rhat:', length(r)),
  paste('min_neff_ratio:', min(nr, na.rm = TRUE)),
  paste('divergent:', div),
  paste('max_treedepth:', td),
  paste('bfmi:', if (is.null(bfmi)) NA else paste(round(bfmi, 3), collapse = ',')),
  paste('warnings:', paste(names(warnings()), collapse = ' | '))
)
writeLines(info, file.path(outdir, paste0('mv_fitinfo_', tag, '.txt')))
cat(paste(info, collapse = '\n'), '\n')
