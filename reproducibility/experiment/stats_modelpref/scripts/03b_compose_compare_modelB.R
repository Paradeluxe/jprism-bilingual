# -*- coding: utf-8 -*-
# Two-model language-share comparison on model B fits: Arete-27B vs Qwen3.8-27B.
#
# Reads the two multivariate ILR brms fits (Arete fitted here with exactly the same
# specification as Qwen3.8 in experiment/stats_ilr) and computes, from posterior draws:
#
#   1. model-level lens-balanced Aitchison composition, equal-weight over the 27
#      lens x prompt x probe-family cells (3 lenses x 3 prompts x 3 item types), per draw;
#   2. Arete - Qwen3.8 difference for the five band shares (percentage points) and the
#      four ILR coordinates, posterior median, 95% CrI, probability of direction;
#   3. the same model difference within each lens (direction stability check);
#   4. model x lens contrasts: difference in lens effects between the two models;
#   5. a descriptive *arithmetic* lens-balanced composition from the item-level observed
#      shares, with a paired cluster bootstrap over probes (caveat check for Aitchison vs
#      arithmetic composition).
#
# Env vars (all optional): MP_OUT, MP_DATA, ILR_RESULTS, ILR_DATA, MP_BOOT
#
# Outputs under <MP_OUT>/ (experiment/stats_modelpref/results/):
#   composition_modellevel.csv    model x component posterior summary (Aitchison scale)
#   composition_by_lens.csv       model x lens x component posterior summary
#   diff_modellevel.csv           Arete - Qwen3.8 model-level posterior difference
#   diff_by_lens.csv              Arete - Qwen3.8 within-lens posterior difference
#   model_x_lens.csv              model x lens contrasts (difference of model differences)
#   lens_stability.csv            direction-consistency summary across the three lenses
#   observed_arithmetic.csv       descriptive arithmetic composition + probe bootstrap
#   compare_provenance.txt        model/draw/diagnostic provenance

suppressMessages({
  library(brms)
  library(posterior)
})

outdir    <- Sys.getenv('MP_OUT', file.path('experiment', 'stats_modelpref', 'results'))
mp_data   <- Sys.getenv('MP_DATA', file.path('experiment', 'stats_modelpref', 'data'))
ilr_res   <- Sys.getenv('ILR_RESULTS', file.path('experiment', 'stats_ilr', 'results'))
ilr_data  <- Sys.getenv('ILR_DATA', file.path('experiment', 'stats_ilr', 'data'))
n_boot    <- as.integer(Sys.getenv('MP_BOOT', '2000'))
dir.create(outdir, showWarnings = FALSE, recursive = TRUE)

TAGS <- c('arete-27b', 'qwen3.8-27b')
BANDS <- c('en', 'zh', 'ru', 'other', 'non')
RESP <- c('z1', 'z2', 'z3', 'z4')
LENS <- c('en', 'zh', 'ru')
ITYPE <- c('P1', 'P3', 'P4')
PROMPT <- c('en', 'zh', 'ru')

## 5 x 4 orthonormal pivot ILR basis, rows = parts (en, zh, ru, other, non)
Vb <- matrix(c(
  sqrt(4/5), -sqrt(4/5)/4, -sqrt(4/5)/4, -sqrt(4/5)/4, -sqrt(4/5)/4,
  0, sqrt(3/4), -sqrt(3/4)/3, -sqrt(3/4)/3, -sqrt(3/4)/3,
  0, 0, sqrt(2/3), -sqrt(2/3)/2, -sqrt(2/3)/2,
  0, 0, 0, sqrt(1/2), -sqrt(1/2)), nrow = 5, ncol = 4, byrow = FALSE)
stopifnot(all.equal(Vb %*% t(Vb) + matrix(1/5, 5, 5), diag(5), tolerance = 1e-12))

## ---------------- fits ----------------
fits <- list()
fits[['arete-27b']] <- readRDS(file.path(ilr_res, 'mvb_fit_arete-27b.rds'))
fits[['qwen3.8-27b']] <- readRDS(file.path(ilr_res, 'mvb_fit_qwen3.8-27b.rds'))
fstr <- function(m) {
  f <- m$formula
  forms <- vapply(f$forms, function(x) paste(deparse(x$formula), collapse = ' '),
                  character(1))
  paste(paste(names(forms), forms, sep = ': '), collapse = ' | ')
}
cat('arete formula:   ', fstr(fits[['arete-27b']]), '\n')
cat('qwen3.8 formula: ', fstr(fits[['qwen3.8-27b']]), '\n')
stopifnot(identical(fstr(fits[['arete-27b']]), fstr(fits[['qwen3.8-27b']])))
stopifnot(isTRUE(fits[['arete-27b']]$formula$rescor),
          isTRUE(fits[['qwen3.8-27b']]$formula$rescor))
nd <- vapply(fits, function(m) as.integer(posterior::ndraws(m)), integer(1))
cat('draws per model:', paste(names(nd), nd, collapse = ', '), '\n')
ndraws_use <- min(nd)

## ---------------- prediction grid: 27 lens x prompt x probe-family cells ----------------
grid <- expand.grid(lens_lang = factor(LENS, levels = LENS),
                    prompt_lang = factor(PROMPT, levels = PROMPT),
                    item_type = factor(ITYPE, levels = ITYPE),
                    KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE)
grid <- grid[order(grid$lens_lang, grid$prompt_lang, grid$item_type), ]
rownames(grid) <- NULL
stopifnot(nrow(grid) == 27L)
cat('grid cells:', nrow(grid), '\n')

epred <- list()
for (tg in TAGS) {
  ep <- posterior_epred(fits[[tg]], newdata = grid, re_formula = NA)
  if (length(dim(ep)) == 2L) {                 # defensive: draws x (nobs*nresp)
    stop('unexpected posterior_epred shape for ', tg)
  }
  stopifnot(dim(ep)[1] == nd[[tg]], dim(ep)[2] == nrow(grid), dim(ep)[3] == 4L)
  if (identical(dimnames(ep)[[3]], RESP)) {
    # ok
  } else if (setequal(dimnames(ep)[[3]], RESP)) {
    ep <- ep[, , RESP, drop = FALSE]
  } else {
    stop('unexpected response order for ', tg, ': ', paste(dimnames(ep)[[3]], collapse = ','))
  }
  epred[[tg]] <- ep[seq_len(ndraws_use), , , drop = FALSE]
  cat(tg, ': epred', paste(dim(epred[[tg]]), collapse = ' x '), '\n')
}

## ---------------- composition helpers ----------------
# Aitchison (geometric) composition from mean ILR coordinates, per draw.
comp_from_eta <- function(eta, idx) {
  zm <- matrix(NA_real_, dim(eta)[1], 4)
  for (j in 1:4) zm[, j] <- rowMeans(eta[, idx, j, drop = FALSE])
  colnames(zm) <- RESP
  clr <- zm %*% t(Vb)
  p <- exp(clr)
  p <- p / rowSums(p)
  colnames(p) <- BANDS
  list(z = zm, p = p)
}

# helpers for posterior summaries
summ_vec <- function(x, mult = 1, label_scale = 'identity') {
  x <- x * mult
  q <- quantile(x, c(0.025, 0.5, 0.975), names = FALSE)
  data.frame(median = q[2], l95 = q[1], u95 = q[3], mean = mean(x), sd = sd(x),
             p_gt0 = mean(x > 0), p_lt0 = mean(x < 0),
             pd = max(mean(x > 0), mean(x < 0)), n_draws = length(x))
}

## ---------------- 1. absolute model-level compositions ----------------
comp_rows <- list()
by_lens_rows <- list()
for (tg in TAGS) {
  eta <- epred[[tg]]
  ## lens-balanced model level: all 27 cells equal weight
  cm <- comp_from_eta(eta, seq_len(nrow(grid)))
  for (j in seq_along(BANDS)) {
    s <- summ_vec(100 * cm$p[, j])
    comp_rows[[length(comp_rows) + 1]] <- data.frame(
      model = tg, scale = 'band_pct', component = BANDS[j],
      median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
      stringsAsFactors = FALSE)
  }
  for (j in seq_along(RESP)) {
    s <- summ_vec(cm$z[, j])
    comp_rows[[length(comp_rows) + 1]] <- data.frame(
      model = tg, scale = 'ilr', component = RESP[j],
      median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
      stringsAsFactors = FALSE)
  }
  for (L in LENS) {
    idx <- which(grid$lens_lang == L)
    cl <- comp_from_eta(eta, idx)
    for (j in seq_along(BANDS)) {
      s <- summ_vec(100 * cl$p[, j])
      by_lens_rows[[length(by_lens_rows) + 1]] <- data.frame(
        model = tg, lens_lang = L, scale = 'band_pct', component = BANDS[j],
        median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
        stringsAsFactors = FALSE)
    }
    for (j in seq_along(RESP)) {
      s <- summ_vec(cl$z[, j])
      by_lens_rows[[length(by_lens_rows) + 1]] <- data.frame(
        model = tg, lens_lang = L, scale = 'ilr', component = RESP[j],
        median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
        stringsAsFactors = FALSE)
    }
  }
}
comp_out <- do.call(rbind, comp_rows)
write.csv(comp_out, file.path(outdir, 'composition_modellevel.csv'), row.names = FALSE)
write.csv(do.call(rbind, by_lens_rows), file.path(outdir, 'composition_by_lens.csv'),
          row.names = FALSE)

## ---------------- 2. model-level Arete - Qwen3.8 difference ----------------
# compositions are computed per draw for each model; difference uses draw index pairing
# (independent posteriors -> paired index is a valid draw from the difference distribution)
comp_bal <- lapply(epred, function(eta) comp_from_eta(eta, seq_len(nrow(grid))))
diff_rows <- list()
for (j in seq_along(BANDS)) {
  d <- 100 * (comp_bal[['arete-27b']]$p[, j] - comp_bal[['qwen3.8-27b']]$p[, j])
  s <- summ_vec(d)
  diff_rows[[length(diff_rows) + 1]] <- data.frame(
    scale = 'band_pp', component = BANDS[j], comparison = 'arete-27b_minus_qwen3.8-27b',
    median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
    p_gt0 = s$p_gt0, p_lt0 = s$p_lt0, pd = s$pd, n_draws = s$n_draws,
    stringsAsFactors = FALSE)
}
for (j in seq_along(RESP)) {
  d <- comp_bal[['arete-27b']]$z[, j] - comp_bal[['qwen3.8-27b']]$z[, j]
  s <- summ_vec(d)
  diff_rows[[length(diff_rows) + 1]] <- data.frame(
    scale = 'ilr', component = RESP[j], comparison = 'arete-27b_minus_qwen3.8-27b',
    median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
    p_gt0 = s$p_gt0, p_lt0 = s$p_lt0, pd = s$pd, n_draws = s$n_draws,
    stringsAsFactors = FALSE)
}
diff_out <- do.call(rbind, diff_rows)
write.csv(diff_out, file.path(outdir, 'diff_modellevel.csv'), row.names = FALSE)

## ---------------- 3. within-lens Arete - Qwen3.8 difference ----------------
by_lens_diff <- list()
lens_draws <- list()   # store per-lens differences per draw for stability metrics
for (L in LENS) {
  idx <- which(grid$lens_lang == L)
  cA <- comp_from_eta(epred[['arete-27b']], idx)
  cQ <- comp_from_eta(epred[['qwen3.8-27b']], idx)
  lens_draws[[L]] <- list(
    band = 100 * (cA$p - cQ$p),
    ilr = cA$z - cQ$z)
  for (j in seq_along(BANDS)) {
    s <- summ_vec(lens_draws[[L]]$band[, j])
    by_lens_diff[[length(by_lens_diff) + 1]] <- data.frame(
      lens_lang = L, scale = 'band_pp', component = BANDS[j],
      comparison = 'arete-27b_minus_qwen3.8-27b',
      median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
      p_gt0 = s$p_gt0, p_lt0 = s$p_lt0, pd = s$pd, n_draws = s$n_draws,
      stringsAsFactors = FALSE)
  }
  for (j in seq_along(RESP)) {
    s <- summ_vec(lens_draws[[L]]$ilr[, j])
    by_lens_diff[[length(by_lens_diff) + 1]] <- data.frame(
      lens_lang = L, scale = 'ilr', component = RESP[j],
      comparison = 'arete-27b_minus_qwen3.8-27b',
      median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
      p_gt0 = s$p_gt0, p_lt0 = s$p_lt0, pd = s$pd, n_draws = s$n_draws,
      stringsAsFactors = FALSE)
  }
}
by_lens_diff_out <- do.call(rbind, by_lens_diff)
write.csv(by_lens_diff_out, file.path(outdir, 'diff_by_lens.csv'), row.names = FALSE)

## ---------------- 3b. supplementary: difference within each lens x prompt cell ----------------
# Diagnostic for where the lens-level difference comes from: the model difference per
# lens x prompt cell (averaged over the 3 probe families), on both scales.
lp_rows <- list()
for (L in LENS) {
  for (P in PROMPT) {
    idx <- which(grid$lens_lang == L & grid$prompt_lang == P)
    cA <- comp_from_eta(epred[['arete-27b']], idx)
    cQ <- comp_from_eta(epred[['qwen3.8-27b']], idx)
    db <- 100 * (cA$p - cQ$p)
    dz <- cA$z - cQ$z
    for (j in seq_along(BANDS)) {
      s <- summ_vec(db[, j])
      lp_rows[[length(lp_rows) + 1]] <- data.frame(
        lens_lang = L, prompt_lang = P, scale = 'band_pp', component = BANDS[j],
        median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
        p_gt0 = s$p_gt0, p_lt0 = s$p_lt0, pd = s$pd, n_draws = s$n_draws,
        stringsAsFactors = FALSE)
    }
    for (j in seq_along(RESP)) {
      s <- summ_vec(dz[, j])
      lp_rows[[length(lp_rows) + 1]] <- data.frame(
        lens_lang = L, prompt_lang = P, scale = 'ilr', component = RESP[j],
        median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
        p_gt0 = s$p_gt0, p_lt0 = s$p_lt0, pd = s$pd, n_draws = s$n_draws,
        stringsAsFactors = FALSE)
    }
  }
}
write.csv(do.call(rbind, lp_rows), file.path(outdir, 'diff_by_lens_prompt.csv'),
          row.names = FALSE)

## ---------------- 4. model x lens contrasts ----------------
# (A_L - Q_L) - (A_en - Q_en)  per draw, on band shares (pp) and ILR coordinates.
mxl_rows <- list()
other_lenses <- setdiff(LENS, 'en')
for (L in other_lenses) {
  for (sc in c('band', 'ilr')) {
    dd <- lens_draws[[L]][[sc]] - lens_draws[['en']][[sc]]
    comps <- if (sc == 'band') BANDS else RESP
    mult <- if (sc == 'band') 100 else 1
    for (j in seq_along(comps)) {
      d <- dd[, j]
      s <- summ_vec(d)
      mxl_rows[[length(mxl_rows) + 1]] <- data.frame(
        scale = if (sc == 'band') 'band_pp' else 'ilr',
        contrast = paste0('lens_', L, '_minus_lens_en'),
        component = comps[j],
        median = s$median, l95 = s$l95, u95 = s$u95, mean = s$mean, sd = s$sd,
        p_gt0 = s$p_gt0, p_lt0 = s$p_lt0, pd = s$pd, n_draws = s$n_draws,
        stringsAsFactors = FALSE)
    }
  }
}
mxl_out <- do.call(rbind, mxl_rows)
write.csv(mxl_out, file.path(outdir, 'model_x_lens.csv'), row.names = FALSE)

## ---------------- 5. lens stability summary ----------------
stab_rows <- list()
for (sc in c('band', 'ilr')) {
  comps <- if (sc == 'band') BANDS else RESP
  for (j in seq_along(comps)) {
    comp <- comps[j]
    lens_med <- vapply(LENS, function(L) median(lens_draws[[L]][[sc]][, j]), numeric(1))
    lens_pd  <- vapply(LENS, function(L) {
      x <- lens_draws[[L]][[sc]][, j]
      max(mean(x > 0), mean(x < 0))
    }, numeric(1))
    scale_name <- if (sc == 'band') 'band_pp' else 'ilr'
    bal_row <- diff_out[diff_out$scale == scale_name & diff_out$component == comp, ]
    bal_med <- bal_row$median[1]
    bal_sign <- sign(bal_med)
    lens_signs <- sign(lens_med)
    same <- lens_signs == bal_sign
    # posterior probability that all three lens-level differences share one sign
    signs <- sapply(LENS, function(L) sign(lens_draws[[L]][[sc]][, j]))
    all_same_draw <- (signs[, 1] == signs[, 2]) & (signs[, 2] == signs[, 3])
    p_all_same <- mean(all_same_draw)
    # and that the common sign matches the lens-balanced sign
    common_is_bal <- mean(all_same_draw & (signs[, 1] == bal_sign))
    stab_rows[[length(stab_rows) + 1]] <- data.frame(
      scale = if (sc == 'band') 'band_pp' else 'ilr', component = comp,
      balanced_median = bal_med,
      balanced_sign = bal_sign,
      lens_en_median = lens_med['en'], lens_zh_median = lens_med['zh'],
      lens_ru_median = lens_med['ru'],
      lens_en_pd = lens_pd['en'], lens_zh_pd = lens_pd['zh'],
      lens_ru_pd = lens_pd['ru'],
      n_lens_same_sign_as_balanced = sum(same),
      all_lens_same_sign_as_balanced = all(same),
      p_all_three_lens_same_sign = p_all_same,
      p_all_three_same_sign_as_balanced = common_is_bal,
      stringsAsFactors = FALSE)
  }
}
stab_out <- do.call(rbind, stab_rows)
write.csv(stab_out, file.path(outdir, 'lens_stability.csv'), row.names = FALSE)

## ---------------- 6. descriptive arithmetic composition (observed shares) ----------------
read_items <- function(tg) {
  p <- if (tg == 'arete-27b') file.path(mp_data, paste0('ilr_items_', tg, '.csv'))
       else file.path(ilr_data, paste0('ilr_items_', tg, '.csv'))
  d <- read.csv(p, stringsAsFactors = FALSE)
  stopifnot(nrow(d) == 2700L)
  d
}
items <- lapply(TAGS, read_items); names(items) <- TAGS
key <- c('lens_lang', 'prompt_lang', 'item_type', 'item_idx', 'item_key')
stopifnot(identical(items[[1]][key], items[[2]][key]))
obs_cols <- paste0('obs_', BANDS)
per_probe <- lapply(items, function(d) {
  agg <- aggregate(d[, obs_cols], by = list(probe = d$item_key), FUN = mean)
  agg <- agg[order(agg$probe), ]
  as.matrix(agg[, obs_cols])
})
stopifnot(identical(dim(per_probe[['arete-27b']]), dim(per_probe[['qwen3.8-27b']])))
stopifnot(identical(rownames(per_probe[['arete-27b']]), rownames(per_probe[['qwen3.8-27b']])))
n_probe <- nrow(per_probe[['arete-27b']])
# arithmetic model-level composition: mean over the 300 probes (= exact equal weight
# over the 3 lens x 3 prompt x 3 probe-family cells, since 100 probes per item type)
arith_mean <- lapply(per_probe, function(m) colMeans(m) * 100)
arith_diff <- arith_mean[['arete-27b']] - arith_mean[['qwen3.8-27b']]

# paired cluster bootstrap over probed items (shared probes)
set.seed(20261125)
boot_mat <- matrix(NA_real_, n_boot, 5)
for (b in seq_len(n_boot)) {
  ids <- sample.int(n_probe, n_probe, replace = TRUE)
  ma <- colMeans(per_probe[['arete-27b']][ids, , drop = FALSE])
  mq <- colMeans(per_probe[['qwen3.8-27b']][ids, , drop = FALSE])
  boot_mat[b, ] <- 100 * (ma - mq)
}
arith_rows <- list()
for (j in seq_along(BANDS)) {
  q <- quantile(boot_mat[, j], c(0.025, 0.975), names = FALSE)
  arith_rows[[length(arith_rows) + 1]] <- data.frame(
    band = BANDS[j],
    arete_mean_pct = arith_mean[['arete-27b']][j],
    qwen38_mean_pct = arith_mean[['qwen3.8-27b']][j],
    diff_pp = arith_diff[j],
    diff_boot_l95 = q[1], diff_boot_u95 = q[2],
    boot_p_gt0 = mean(boot_mat[, j] > 0),
    boot_pd = max(mean(boot_mat[, j] > 0), mean(boot_mat[, j] < 0)),
    stringsAsFactors = FALSE)
}
arith_out <- do.call(rbind, arith_rows)
# per-lens descriptive arithmetic composition (same weighting within lens)
lens_arith <- list()
for (L in LENS) {
  rows <- list()
  for (tg in TAGS) {
    d <- items[[tg]]; d <- d[d$lens_lang == L, ]
    rows[[length(rows) + 1]] <- data.frame(
      model = tg, lens_lang = L, band = BANDS,
      mean_pct = 100 * colMeans(d[, obs_cols]), stringsAsFactors = FALSE)
  }
  lens_arith[[L]] <- do.call(rbind, rows)
}
arith_lens_out <- do.call(rbind, lens_arith)
write.csv(arith_out, file.path(outdir, 'observed_arithmetic.csv'), row.names = FALSE)
write.csv(arith_lens_out, file.path(outdir, 'observed_arithmetic_by_lens.csv'),
          row.names = FALSE)

## ---------------- 7. provenance + diagnostics ----------------
diag_lines <- character(0)
for (tg in TAGS) {
  m <- fits[[tg]]
  sf <- summary(m)$fixed
  r <- brms::rhat(m); nr <- brms::neff_ratio(m)
  np <- brms::nuts_params(m)
  div <- sum(np$Value[np$Parameter == 'divergent__'])
  tdmax <- max(np$Value[np$Parameter == 'treedepth__'])
  sim <- m$fit@sim
  diag_lines <- c(diag_lines,
    paste0(tg, ': ndraws=', posterior::ndraws(m), ' chains=', sim$chains,
           ' iter=', sim$iter, ' warmup=', sim$warmup,
           ' max_rhat_all=', signif(max(r, na.rm = TRUE), 5),
           ' max_rhat_fixed=', signif(max(sf$Rhat, na.rm = TRUE), 5),
           ' min_bulk_ess_fixed=', round(min(sf$Bulk_ESS, na.rm = TRUE)),
           ' min_tail_ess_fixed=', round(min(sf$Tail_ESS, na.rm = TRUE)),
           ' min_neff_ratio_all=', signif(min(nr, na.rm = TRUE), 4),
           ' divergent=', div, ' max_treedepth=', tdmax),
    paste0(tg, ': formula=', {
      fm <- fits[[tg]]$formula
      paste(vapply(fm$forms, function(x) paste(deparse(x$formula), collapse = ' '),
                   character(1)), collapse = ' | ')
    }))
}
prov <- c(
  'Two-model language-share comparison: Arete-27B vs Qwen3.8-27B',
  paste('postprocessed:', format(Sys.time())),
  paste('arete fit:', file.path(ilr_res, 'mvb_fit_arete-27b.rds')),
  paste('qwen3.8 fit:', file.path(ilr_res, 'mvb_fit_qwen3.8-27b.rds')),
  paste('arete data:', file.path(mp_data, 'ilr_items_arete-27b.csv')),
  paste('qwen3.8 data:', file.path(ilr_data, 'ilr_items_qwen3.8-27b.csv')),
  paste('draws used:', ndraws_use, '(min across the two fits)'),
  paste('grid:', nrow(grid), 'cells = 3 lenses x 3 prompts x 3 probe families (item_type)'),
  'model-level composition: equal weight over all 27 cells, Aitchison composition from',
  '  posterior mean ILR coordinates per draw (inverse pivot ILR), i.e. geometric means;',
  '  population level (re_formula = NA, probe random effects averaged out).',
  'difference: Arete-27B minus Qwen3.8-27B, paired by posterior draw index',
  '  (independent posteriors; index pairing is a valid draw of the difference).',
  'bands pp = percentage points of the lens-balanced Aitchison composition;',
  '  ILR units = log-ratio units.',
  'within-lens: same construction restricted to the 9 cells of each lens.',
  'model x lens: (A_L - Q_L) - (A_en - Q_en) per draw.',
  'arithmetic descriptive: item-level observed arithmetic shares, equal weight over the',
  '  300 probes x 9 lens/prompt cells (identical to the balanced 27-cell weighting),',
  '  paired cluster bootstrap over the 300 probes, 2000 replicates, seed 20261125.',
  '',
  'Sampler / convergence of the two fits:',
  diag_lines)
writeLines(prov, file.path(outdir, 'compare_provenance.txt'))

cat('WROTE two-model comparison outputs to', outdir, '\n')
cat(paste(prov, collapse = '\n'), '\n')
