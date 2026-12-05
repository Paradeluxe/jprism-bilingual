suppressPackageStartupMessages({
  library(lme4); library(lmerTest)
})
options(contrasts = c('contr.sum', 'contr.poly'))

TAGS <- c('gemma4-e2b', 'gemma4-e4b', 'gemma4-12b', 'qwen3-0.6b',
          'qwen3-4b', 'qwen3-8b', 'qwen3-14b', 'qwen3.5-0.8b',
          'qwen3.5-2b', 'qwen3.5-9b', 'qwen3.6-27b', 'qwen3.8-27b', 'arete-27b')
rows <- list()
term_rows <- list()

check_fit <- function(m) {
  msgs <- if (!is.null(m@optinfo$conv$lme4$messages)) m@optinfo$conv$lme4$messages else character(0)
  sing <- isSingular(m, tol = 1e-4)
  vc <- VarCorr(m)
  corr_max <- 0
  for (g in names(vc)) {
    cm <- attr(vc[[g]], 'correlation')
    if (!is.null(cm) && nrow(cm) > 1) {
      corr_max <- max(corr_max, max(abs(cm[upper.tri(cm)]), na.rm = TRUE))
    }
  }
  X <- model.matrix(m)
  rank_ok <- qr(X)$rank == ncol(X)
  list(converged = length(msgs) == 0, singular = sing, corr_max = corr_max,
       rank_ok = rank_ok,
       bad = (length(msgs) > 0) || sing || corr_max > .9 || !rank_ok)
}

drop_smallest_slope <- function(m, slopes) {
  vc <- VarCorr(m)
  g <- names(vc)[1]
  mat <- as.matrix(vc[[g]])
  rn <- rownames(mat)
  vars <- diag(mat)
  names(vars) <- rn
  fac_var <- sapply(slopes, function(f) mean(vars[startsWith(rn, f)], na.rm = TRUE))
  if (all(is.na(fac_var))) return(NULL)
  drop <- names(which.min(fac_var))
  setdiff(slopes, drop)
}

fit_barr <- function(fixed_str, dat, tag, dv, slopes, rf = 'item') {
  cur <- slopes
  steps <- 0
  final_m <- NULL
  repeat {
    rand <- if (length(cur) == 0) sprintf('(1 | %s)', rf)
            else sprintf('(1 + %s | %s)', paste(cur, collapse = ' + '), rf)
    f <- as.formula(paste(fixed_str, '+', rand))
    m <- tryCatch(lmer(f, data = dat, REML = TRUE,
                       control = lmerControl(check.conv.singular = 'ignore')),
                  error = function(e) NULL)
    steps <- steps + 1
    if (is.null(m)) break
    final_m <- m
    chk <- check_fit(m)
    if (!chk$bad || length(cur) == 0 || steps > 6) break
    nxt <- drop_smallest_slope(m, cur)
    if (is.null(nxt) || length(nxt) == length(cur)) break
    cur <- nxt
  }
  if (is.null(final_m)) return(invisible(NULL))
  chk <- check_fit(final_m)
  rows[[length(rows) + 1]] <<- data.frame(
    tag = tag, dv = dv,
    final_random = if (length(cur) == 0) sprintf('(1 | %s)', rf)
                   else sprintf('(1 + %s | %s)', paste(cur, collapse = ' + '), rf),
    steps = steps, converged = chk$converged, singular = chk$singular,
    corr_max = round(chk$corr_max, 3), rank_ok = chk$rank_ok,
    fit_failed = chk$bad, stringsAsFactors = FALSE)
  an <- tryCatch(anova(final_m), error = function(e) NULL)
  if (!is.null(an)) {
    for (ef in rownames(an)) {
      if (ef == '(Intercept)') next
      term_rows[[length(term_rows) + 1]] <<- data.frame(
        tag = tag, dv = dv, effect = ef, F = an[ef, 'F value'],
        df1 = an[ef, 'NumDF'], df2 = an[ef, 'DenDF'],
        p = an[ef, 'Pr(>F)'], stringsAsFactors = FALSE)
    }
  }
  invisible(NULL)
}

items <- read.csv('experiment/stats_mixed/data/item_level_core.csv')
items$prompt_lang <- factor(items$prompt_lang)
items$lens_lang <- factor(items$lens_lang)
items$item_type <- factor(items$item_type)
items$item <- items$item_key
items$ang_pool <- asin(sqrt(pmin(pmax(items$pool_blackout, 0), 1)))
for (tag in TAGS) {
  s <- items[items$tag == tag, ]
  for (b in c('en', 'zh', 'ru', 'other', 'non')) {
    fit_barr(sprintf('arcsin_%s ~ prompt_lang * lens_lang * item_type', b),
             s, tag, paste0('share_', b), c('prompt_lang', 'lens_lang'))
  }
  fit_barr('ang_pool ~ prompt_lang * lens_lang * item_type',
           s, tag, 'blackout_pool', c('prompt_lang', 'lens_lang'))
}

bo <- read.csv('experiment/stats_mixed/data/blackout_exclusive.csv')
bo <- bo[bo$tag %in% TAGS, ]
bo$prompt_lang <- factor(bo$prompt_lang); bo$lens_lang <- factor(bo$lens_lang)
bo$item_type <- factor(bo$item_type); bo$item <- bo$item_key
bo$ang_excl <- asin(sqrt(pmin(pmax(bo$rate, 0), 1)))
bo$ang_alive <- asin(sqrt(pmin(pmax(bo$rate_alive, 0), 1)))
for (tag in TAGS) {
  s <- bo[bo$tag == tag, ]
  fit_barr('ang_excl ~ prompt_lang * lens_lang * item_type',
           s, tag, 'blackout_excl', c('prompt_lang', 'lens_lang'))
  fit_barr('ang_alive ~ prompt_lang * lens_lang * item_type',
           s, tag, 'blackout_alive', c('prompt_lang', 'lens_lang'))
}

ov <- read.csv('experiment/stats_mixed/data/overlap_long_stw.csv')
ov$sem_type <- factor(ov$sem_type, levels = c('cross', 'cross_ordered', 'identical', 'identical_ordered'))
ov$prompt <- factor(ov$prompt); ov$family <- factor(ov$family)
for (tag in TAGS) {
  s <- ov[ov$tag == tag, ]
  fit_barr('ang ~ sem_type * prompt * family', s, tag, 'overlap',
           c('sem_type', 'prompt'), rf = 'probe')
}

write.csv(do.call(rbind, rows), 'experiment/stats_mixed/results/barr_model_selection.csv', row.names = FALSE)
write.csv(do.call(rbind, term_rows), 'experiment/stats_mixed/results/barr_terms.csv', row.names = FALSE)
cat('models', nrow(do.call(rbind, rows)), '\n')
