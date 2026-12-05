# -*- coding: utf-8 -*-
# Post-processing for the brms multivariate ILR model (MAIN PILOT).
#
# Reads <outdir>/mv_fit_<tag>.rds produced by fit_brms_mv.R and writes:
#   mv_fixed_<tag>.csv          fixed-effect posterior summary (108 coefficients)
#   mv_diag_<tag>.csv           sampler + convergence diagnostics
#   mv_joint_<tag>.csv          approximate Type III-style joint Wald tests
#                               (per ILR coordinate and composition-wide)
#   mv_contrasts_<tag>.csv      marginal contrasts on each ILR coordinate
#   mv_cellmeans_<tag>.csv      model-implied band shares (%) per prompt x lens
#   mv_share_effects_<tag>.csv  model-implied prompt/lens/item effects on band
#                               shares (percentage points), 95% CI, sign probability
#   mv_vcov_<tag>.csv           random-effect / residual covariance parameters
#   mv_analyze_<tag>.txt        provenance of the post-processing
#
# Joint tests: with sum-to-zero contrasts the coefficient blocks of an effect are the
# Type III contrasts. For each effect we compute a Wald-type test from the posterior
# mean and posterior covariance of the coefficient block:
#       chi2 = b' V^-1 b,  df = length(b),  p = P(chi2_df > chi2)
# The GLM posterior covariance with brms' default (flat) priors on fixed effects is
# the usual likelihood covariance, so this is the Bayesian analogue of the lmerTest
# Type III F test, applied jointly to the whole 4-part composition when the block
# spans all four ILR coordinates.
#
# Parameters through environment variables: ILR_TAG, ILR_OUT, ILR_DATA.

suppressMessages({
  library(brms)
  library(posterior)
})

tag    <- Sys.getenv('ILR_TAG')
outdir <- Sys.getenv('ILR_OUT', file.path('experiment', 'stats_ilr', 'results'))
datadir <- Sys.getenv('ILR_DATA', file.path('experiment', 'stats_ilr', 'data'))
stopifnot(nzchar(tag))

d <- read.csv(file.path(datadir, paste0('ilr_items_', tag, '.csv')), stringsAsFactors = FALSE)
m <- readRDS(file.path(outdir, paste0('mvb_fit_', tag, '.rds')))
cat('loaded model for', tag, '\n')

RESP <- c('z1', 'z2', 'z3', 'z4')
BANDS <- c('en', 'zh', 'ru', 'other', 'non')

## ---------------- 1. fixed effects ----------------
fx  <- fixef(m)                    # 108 x 4 (Estimate, Est.Error, Q2.5, Q97.5)
dr  <- fixef(m, summary = FALSE)   # ndraws x 108
stopifnot(identical(colnames(dr), rownames(fx)))
nm <- rownames(fx)
response <- sub('^([^_]+)_.*$', '\\1', nm)
term     <- sub('^[^_]+_', '', nm)
pd <- pmax(colMeans(dr > 0), colMeans(dr < 0))
sf <- summary(m)$fixed
fixed_out <- data.frame(
  tag = tag, response = response, term = term,
  estimate = fx[, 'Estimate'], se = fx[, 'Est.Error'],
  l95 = fx[, 'Q2.5'], u95 = fx[, 'Q97.5'], pd = pd,
  rhat = sf[match(nm, rownames(sf)), 'Rhat'],
  bulk_ess = sf[match(nm, rownames(sf)), 'Bulk_ESS'],
  tail_ess = sf[match(nm, rownames(sf)), 'Tail_ESS'],
  stringsAsFactors = FALSE)
write.csv(fixed_out, file.path(outdir, paste0('mv_fixed_', tag, '.csv')), row.names = FALSE)

## ---------------- 2. diagnostics ----------------
r_all <- brms::rhat(m)
nr_all <- brms::neff_ratio(m)
np <- brms::nuts_params(m)
div <- sum(np$Value[np$Parameter == 'divergent__'])
tdmax <- max(np$Value[np$Parameter == 'treedepth__'])
ndraws <- nrow(dr)
diag_out <- data.frame(
  metric = c('n_draws', 'max_rhat_all_params', 'min_neff_ratio_all_params',
             'n_params_rhat', 'max_rhat_fixed', 'min_bulk_ess_fixed',
             'min_tail_ess_fixed', 'divergences', 'max_treedepth',
             'treedepth_hits_at_max', 'tag', 'chains', 'iter', 'warmup'),
  value = c(ndraws, max(r_all, na.rm = TRUE), min(nr_all, na.rm = TRUE),
            length(r_all), max(sf$Rhat, na.rm = TRUE), min(sf$Bulk_ESS, na.rm = TRUE),
            min(sf$Tail_ESS, na.rm = TRUE), div, tdmax,
            sum(np$Value[np$Parameter == 'treedepth__'] == tdmax),
            tag, m$fit@sim$chains, m$fit@sim$iter, m$fit@sim$warmup),
  stringsAsFactors = FALSE)
# BFMI (if available)
bfmi <- tryCatch(brms::bfmi(m), error = function(e) NULL)
if (!is.null(bfmi)) {
  diag_out <- rbind(diag_out,
                    data.frame(metric = paste0('bfmi_chain', seq_along(bfmi)),
                               value = bfmi, stringsAsFactors = FALSE))
}
write.csv(diag_out, file.path(outdir, paste0('mv_diag_', tag, '.csv')), row.names = FALSE)

## ---------------- 3. approximate Type III joint Wald tests ----------------
EFFECTS <- c(
  prompt_lang                      = '^prompt_lang[0-9]+$',
  lens_lang                        = '^lens_lang[0-9]+$',
  item_type                        = '^item_type[0-9]+$',
  'prompt_lang:lens_lang'          = '^prompt_lang[0-9]+:lens_lang[0-9]+$',
  'prompt_lang:item_type'          = '^prompt_lang[0-9]+:item_type[0-9]+$',
  'lens_lang:item_type'            = '^lens_lang[0-9]+:item_type[0-9]+$',
  'prompt_lang:lens_lang:item_type'= '^prompt_lang[0-9]+:lens_lang[0-9]+:item_type[0-9]+$'
)

wald_block <- function(cols) {
  b <- colMeans(dr[, cols, drop = FALSE])
  V <- cov(dr[, cols, drop = FALSE])
  if (length(cols) == 1L) {
    chi2 <- as.numeric(b^2 / V)
  } else {
    chi2 <- as.numeric(t(b) %*% solve(V, b))
  }
  df <- length(cols)
  data.frame(chi2 = chi2, df = df, chi2_per_df = chi2 / df,
             p = pchisq(chi2, df, lower.tail = FALSE, log.p = FALSE))
}

joint_rows <- list()
for (e in names(EFFECTS)) {
  sel <- grepl(EFFECTS[[e]], term)
  for (rs in RESP) {
    cols <- which(response == rs & sel)
    if (!length(cols)) next
    out <- wald_block(cols)
    joint_rows[[length(joint_rows) + 1]] <- data.frame(
      tag = tag, scope = rs, effect = e, n_coef = out$df,
      chi2 = out$chi2, df = out$df, chi2_per_df = out$chi2_per_df, p = out$p,
      stringsAsFactors = FALSE)
  }
  # composition-wide block: all four coordinates jointly
  cols <- which(sel)
  out <- wald_block(cols)
  joint_rows[[length(joint_rows) + 1]] <- data.frame(
    tag = tag, scope = 'composition', effect = e, n_coef = out$df,
    chi2 = out$chi2, df = out$df, chi2_per_df = out$chi2_per_df, p = out$p,
    stringsAsFactors = FALSE)
}
joint_out <- do.call(rbind, joint_rows)
joint_out$neg_log10_p <- -log10(joint_out$p)
write.csv(joint_out, file.path(outdir, paste0('mv_joint_', tag, '.csv')), row.names = FALSE)

## ---------------- 4. marginal contrasts and cell means ----------------
# 27-cell prediction grid (prompt fastest, then lens, then item_type)
grid <- expand.grid(prompt_lang = factor(c('en', 'zh', 'ru'), levels = c('en', 'zh', 'ru')),
                    lens_lang   = factor(c('en', 'zh', 'ru'), levels = c('en', 'zh', 'ru')),
                    item_type   = factor(c('P1', 'P3', 'P4'), levels = c('P1', 'P3', 'P4')),
                    KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE)
ep <- posterior_epred(m, newdata = grid, re_formula = NA)   # ndraws x 27 x 4
stopifnot(identical(dimnames(ep)[[3]], RESP))
eta <- ep

cell_key <- paste(grid$prompt_lang, grid$lens_lang, grid$item_type, sep = '|')

# marginal means over cells (equal weights over the balanced design)
marg <- function(factor_name, level) {
  ids <- which(grid[[factor_name]] == level)
  out <- matrix(NA_real_, ndraws, 4)
  for (j in 1:4) out[, j] <- rowMeans(eta[, ids, j, drop = FALSE])
  colnames(out) <- RESP
  out
}
pr <- lapply(c('en', 'zh', 'ru'), function(l) marg('prompt_lang', l)); names(pr) <- c('en', 'zh', 'ru')
le <- lapply(c('en', 'zh', 'ru'), function(l) marg('lens_lang', l));   names(le) <- c('en', 'zh', 'ru')
it <- lapply(c('P1', 'P3', 'P4'), function(l) marg('item_type', l));   names(it) <- c('P1', 'P3', 'P4')

summ_contrast <- function(a, b, family, contrast) {
  dd <- a - b
  rows <- list()
  for (j in 1:4) {
    v <- dd[, j]
    rows[[j]] <- data.frame(
      tag = tag, family = family, contrast = contrast, coord = RESP[j],
      median = median(v), l95 = quantile(v, 0.025), u95 = quantile(v, 0.975),
      p_pos = mean(v > 0))
  }
  do.call(rbind, rows)
}
contrast_rows <- list()
pairs3 <- list(c('zh', 'en'), c('ru', 'en'), c('ru', 'zh'))
for (pair in pairs3) {
  contrast_rows[[length(contrast_rows) + 1]] <-
    summ_contrast(pr[[pair[1]]], pr[[pair[2]]], 'prompt_main', paste0(pair[1], '-', pair[2]))
  contrast_rows[[length(contrast_rows) + 1]] <-
    summ_contrast(le[[pair[1]]], le[[pair[2]]], 'lens_main', paste0(pair[1], '-', pair[2]))
}
ipairs <- list(c('P3', 'P1'), c('P4', 'P1'), c('P4', 'P3'))
for (pair in ipairs) {
  contrast_rows[[length(contrast_rows) + 1]] <-
    summ_contrast(it[[pair[1]]], it[[pair[2]]], 'item_type_main', paste0(pair[1], '-', pair[2]))
}
contrasts_out <- do.call(rbind, contrast_rows)
write.csv(contrasts_out, file.path(outdir, paste0('mv_contrasts_', tag, '.csv')), row.names = FALSE)

# inverse pivot ILR: clr = z %*% t(V), V = 5 x 4 basis
Vb <- matrix(c(
  sqrt(4/5), -sqrt(4/5)/4, -sqrt(4/5)/4, -sqrt(4/5)/4, -sqrt(4/5)/4,
  0, sqrt(3/4), -sqrt(3/4)/3, -sqrt(3/4)/3, -sqrt(3/4)/3,
  0, 0, sqrt(2/3), -sqrt(2/3)/2, -sqrt(2/3)/2,
  0, 0, 0, sqrt(1/2), -sqrt(1/2)), nrow = 5, ncol = 4, byrow = FALSE)
# reorder basis rows into the band order en, zh, ru, other, non (it already is)
# z -> clr: clr_5 = Vb %*% z_4 ; for each draw and cell
share_arr <- array(NA_real_, dim = c(ndraws, nrow(grid), 5),
                   dimnames = list(NULL, cell_key, BANDS))
for (i in seq_len(nrow(grid))) {
  zmat <- eta[, i, , drop = FALSE][, 1, ]           # ndraws x 4
  clr <- zmat %*% t(Vb)                             # ndraws x 5
  p <- exp(clr)
  share_arr[, i, ] <- p / rowSums(p)
}

# cell means per prompt x lens (average over item_type, equal weights)
pl_key <- paste(grid$prompt_lang, grid$lens_lang, sep = '|')
pl_lv <- unique(pl_key)
cell_rows <- list()
for (pp in pl_lv) {
  ids <- which(pl_key == pp)
  mat <- apply(share_arr[, ids, , drop = FALSE], c(1, 3), mean)   # ndraws x 5
  parts <- strsplit(pp, '|', fixed = TRUE)[[1]]
  for (b in seq_along(BANDS)) {
    v <- 100 * mat[, b]
    cell_rows[[length(cell_rows) + 1]] <- data.frame(
      tag = tag, prompt_lang = parts[1], lens_lang = parts[2], band = BANDS[b],
      mean_pct = mean(v), median_pct = median(v),
      l95_pct = quantile(v, 0.025), u95_pct = quantile(v, 0.975),
      stringsAsFactors = FALSE)
  }
}
cellmeans_out <- do.call(rbind, cell_rows)
write.csv(cellmeans_out, file.path(outdir, paste0('mv_cellmeans_', tag, '.csv')), row.names = FALSE)

# effects on band shares in percentage points
share_marg <- function(factor_name, level) {
  ids <- which(grid[[factor_name]] == level)
  apply(share_arr[, ids, , drop = FALSE], c(1, 3), mean)   # ndraws x 5
}
spr <- lapply(c('en', 'zh', 'ru'), function(l) share_marg('prompt_lang', l)); names(spr) <- c('en', 'zh', 'ru')
sle <- lapply(c('en', 'zh', 'ru'), function(l) share_marg('lens_lang', l));   names(sle) <- c('en', 'zh', 'ru')
sit <- lapply(c('P1', 'P3', 'P4'), function(l) share_marg('item_type', l));   names(sit) <- c('P1', 'P3', 'P4')

share_eff <- function(a, b, family, contrast) {
  dd <- 100 * (a - b)
  rows <- list()
  for (j in seq_along(BANDS)) {
    v <- dd[, j]
    rows[[j]] <- data.frame(
      tag = tag, family = family, contrast = contrast, band = BANDS[j],
      mean_pp = mean(v), median_pp = median(v),
      l95_pp = quantile(v, 0.025), u95_pp = quantile(v, 0.975),
      p_pos = mean(v > 0), stringsAsFactors = FALSE)
  }
  do.call(rbind, rows)
}
eff_rows <- list()
for (pair in pairs3) {
  eff_rows[[length(eff_rows) + 1]] <- share_eff(spr[[pair[1]]], spr[[pair[2]]],
                                                'prompt_main', paste0(pair[1], '-', pair[2]))
  eff_rows[[length(eff_rows) + 1]] <- share_eff(sle[[pair[1]]], sle[[pair[2]]],
                                                'lens_main', paste0(pair[1], '-', pair[2]))
}
for (pair in ipairs) {
  eff_rows[[length(eff_rows) + 1]] <- share_eff(sit[[pair[1]]], sit[[pair[2]]],
                                                'item_type_main', paste0(pair[1], '-', pair[2]))
}
# prompt x lens interaction on shares: difference of prompt effects across lens levels
byl <- function(pr_lv, le_lv) {
  ids <- which(grid$prompt_lang == pr_lv & grid$lens_lang == le_lv)
  apply(share_arr[, ids, , drop = FALSE], c(1, 3), mean)
}
for (pair in pairs3) {
  for (L in c('zh', 'ru')) {
    dd <- 100 * ((byl(pair[1], L) - byl(pair[2], L)) - (byl(pair[1], 'en') - byl(pair[2], 'en')))
    for (j in seq_along(BANDS)) {
      v <- dd[, j]
      eff_rows[[length(eff_rows) + 1]] <- data.frame(
        tag = tag, family = 'prompt_x_lens',
        contrast = paste0('(', pair[1], '-', pair[2], ' | lens ', L, ') - (',
                          pair[1], '-', pair[2], ' | lens en)'),
        band = BANDS[j], mean_pp = mean(v), median_pp = median(v),
        l95_pp = quantile(v, 0.025), u95_pp = quantile(v, 0.975),
        p_pos = mean(v > 0), stringsAsFactors = FALSE)
    }
  }
}
share_effects_out <- do.call(rbind, eff_rows)
write.csv(share_effects_out, file.path(outdir, paste0('mv_share_effects_', tag, '.csv')),
          row.names = FALSE)

## ---------------- 5. variance components ----------------
vcv_rows <- list()
sm <- summary(m)
if (!is.null(sm$random)) {
  for (grp in names(sm$random)) {
    tb <- as.data.frame(sm$random[[grp]])
    tb$parameter <- rownames(tb)
    tb$group <- grp
    vcv_rows[[length(vcv_rows) + 1]] <- tb
  }
}
if (!is.null(sm$spec_pars)) {
  tb <- as.data.frame(sm$spec_pars); tb$parameter <- rownames(tb)
  tb$group <- 'sigma'; vcv_rows[[length(vcv_rows) + 1]] <- tb
}
if (!is.null(sm$rescor_pars)) {
  tb <- as.data.frame(sm$rescor_pars); tb$parameter <- rownames(tb)
  tb$group <- 'rescor'; vcv_rows[[length(vcv_rows) + 1]] <- tb
}
if (length(vcv_rows)) {
  vcv <- do.call(rbind, vcv_rows)
  vcv$tag <- tag
  write.csv(vcv, file.path(outdir, paste0('mv_vcov_', tag, '.csv')), row.names = FALSE)
}

## ---------------- 6. provenance ----------------
writeLines(c(
  paste('tag:', tag),
  paste('model rds:', file.path(outdir, paste0('mvb_fit_', tag, '.rds'))),
  paste('formula:', paste(deparse(formula(m)), collapse = ' ')),
  paste('draws:', ndraws),
  paste('fixed rows:', nrow(fixed_out), ' joint rows:', nrow(joint_out)),
  paste('max_rhat:', max(r_all, na.rm = TRUE), 'divergences:', div),
  paste('postprocessed:', format(Sys.time()))
), file.path(outdir, paste0('mv_analyze_', tag, '.txt')))
cat('WROTE post-processing outputs for', tag, '\n')
