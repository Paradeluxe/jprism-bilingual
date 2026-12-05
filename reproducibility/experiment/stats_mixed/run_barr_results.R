suppressPackageStartupMessages({
  library(lme4); library(lmerTest); library(emmeans)
})
options(contrasts = c('contr.sum', 'contr.poly'))
emm_options(lmerTest.limit = 40000, pbkrtest.limit = 40000)

sel <- read.csv('experiment/stats_mixed/results/barr_model_selection.csv')
sel <- sel[!sel$fit_failed, ]
rows <- list(); jtrows <- list(); termrows <- list(); cmrows <- list()

add_contrasts <- function(m, tag, dv, focus, by, byvars) {
  rhs <- if (length(byvars) == 0) paste0('~ ', focus)
         else paste0('~ ', focus, ' | ', paste(byvars, collapse = '*'))
  em <- tryCatch(emmeans(m, as.formula(rhs), lmer.df = 'satterthwaite'),
                 error = function(e) NULL)
  if (is.null(em)) return(invisible(NULL))
  ct <- tryCatch(as.data.frame(contrast(em, 'pairwise', adjust = 'bonferroni')),
                 error = function(e) NULL)
  if (is.null(ct) || nrow(ct) == 0) return(invisible(NULL))
  lvl <- if (length(byvars)) do.call(paste, c(lapply(byvars, function(v) ct[[v]]), sep = '|')) else 'all'
  rows[[length(rows) + 1]] <<- data.frame(
    tag = tag, dv = dv, focus = focus, by = by, by_level = lvl,
    contrast = as.character(ct$contrast), estimate = ct$estimate, SE = ct$SE,
    df = ct$df, t = ct$t.ratio, p = ct$p.value, stringsAsFactors = FALSE)
  invisible(NULL)
}

add_cells <- function(m, tag, dv, spec) {
  em <- tryCatch(emmeans(m, spec), error = function(e) NULL)
  if (is.null(em)) return(invisible(NULL))
  d <- as.data.frame(em)
  cols <- intersect(c('prompt_lang', 'lens_lang', 'item_type', 'sem_type', 'prompt', 'family'), names(d))
  allcols <- c('prompt_lang', 'lens_lang', 'item_type', 'sem_type', 'prompt', 'family')
  rec <- data.frame(tag = rep(tag, nrow(d)), dv = rep(dv, nrow(d)), stringsAsFactors = FALSE)
  for (c in allcols) rec[[c]] <- if (c %in% cols) as.character(d[[c]]) else NA_character_
  rec$mean_asin <- d$emmean
  rec$mean_pct <- 100 * sin(d$emmean)^2
  cmrows[[length(cmrows) + 1]] <<- rec
  invisible(NULL)
}

add_joint <- function(m, tag, dv, by, byvars, keep) {
  jt <- tryCatch(joint_tests(m, by = byvars), error = function(e) NULL)
  if (is.null(jt)) return(invisible(NULL))
  d <- as.data.frame(jt); d$term <- d[['model term']]
  d$Fval <- d[['F.ratio']]; d$pval <- d[['p.value']]
  for (i in seq_len(nrow(d))) {
    if (!(d$term[i] %in% keep)) next
    lvl <- if (length(byvars)) do.call(paste, c(lapply(byvars, function(v) d[[v]][i]), sep = '|')) else 'all'
    jtrows[[length(jtrows) + 1]] <<- data.frame(
      tag = tag, dv = dv, by = by, by_level = lvl, term = d$term[i],
      df1 = d$df1[i], df2 = d$df2[i], F = d$Fval[i], p = d$pval[i], stringsAsFactors = FALSE)
  }
  invisible(NULL)
}

fit_one <- function(tag, dv, dat, fixed_str, slope_spec, rf) {
  rand <- if (slope_spec == '') sprintf('(1 | %s)', rf) else slope_spec
  f <- as.formula(paste(fixed_str, '+', rand))
  m <- tryCatch(lmer(f, data = dat, REML = TRUE,
                     control = lmerControl(check.conv.singular = 'ignore')),
                error = function(e) NULL)
  if (is.null(m)) return(invisible(NULL))
  an <- tryCatch(anova(m), error = function(e) NULL)
  if (!is.null(an)) for (ef in rownames(an)) {
    if (ef == '(Intercept)') next
    termrows[[length(termrows) + 1]] <<- data.frame(
      tag = tag, dv = dv, effect = ef, F = an[ef, 'F value'],
      df1 = an[ef, 'NumDF'], df2 = an[ef, 'DenDF'], p = an[ef, 'Pr(>F)'],
      stringsAsFactors = FALSE)
  }
  m
}

items <- read.csv('experiment/stats_mixed/data/item_level_core.csv')
items$prompt_lang <- factor(items$prompt_lang)
items$lens_lang <- factor(items$lens_lang)
items$item_type <- factor(items$item_type)
items$item <- items$item_key
items$ang_pool <- asin(sqrt(pmin(pmax(items$pool_blackout, 0), 1)))
for (tag in unique(sel$tag[sel$dv == 'share_en'])) {
  s <- items[items$tag == tag, ]
  for (b in c('en', 'zh', 'ru', 'other', 'non')) {
    dv <- paste0('share_', b)
    row <- sel[sel$tag == tag & sel$dv == dv, ]
    m <- fit_one(tag, dv, s, sprintf('arcsin_%s ~ prompt_lang * lens_lang * item_type', b),
                 row$final_random, 'item')
    if (is.null(m)) next
    for (f in c('lens_lang', 'prompt_lang', 'item_type'))
      add_contrasts(m, tag, dv, f, 'all', character(0))
    add_contrasts(m, tag, dv, 'lens_lang', 'prompt_lang', c('prompt_lang'))
    add_contrasts(m, tag, dv, 'prompt_lang', 'lens_lang', c('lens_lang'))
    add_contrasts(m, tag, dv, 'lens_lang', 'item_type', c('item_type'))
    add_contrasts(m, tag, dv, 'item_type', 'lens_lang', c('lens_lang'))
    add_contrasts(m, tag, dv, 'prompt_lang', 'item_type', c('item_type'))
    add_contrasts(m, tag, dv, 'item_type', 'prompt_lang', c('prompt_lang'))
    add_contrasts(m, tag, dv, 'lens_lang', 'cell', c('prompt_lang', 'item_type'))
    add_contrasts(m, tag, dv, 'prompt_lang', 'cell', c('lens_lang', 'item_type'))
    add_joint(m, tag, dv, 'lens_lang', c('lens_lang'), 'prompt_lang:item_type')
    add_joint(m, tag, dv, 'prompt_lang', c('prompt_lang'), 'lens_lang:item_type')
    add_joint(m, tag, dv, 'item_type', c('item_type'), 'prompt_lang:lens_lang')
    add_cells(m, tag, dv, ~ prompt_lang * lens_lang * item_type)
  }
  dv <- 'blackout_pool'
  row <- sel[sel$tag == tag & sel$dv == dv, ]
  if (nrow(row)) {
    m <- fit_one(tag, dv, s, 'ang_pool ~ prompt_lang * lens_lang * item_type',
                 row$final_random, 'item')
    if (!is.null(m)) {
      for (f in c('lens_lang', 'prompt_lang', 'item_type'))
        add_contrasts(m, tag, dv, f, 'all', character(0))
      add_contrasts(m, tag, dv, 'lens_lang', 'prompt_lang', c('prompt_lang'))
      add_contrasts(m, tag, dv, 'prompt_lang', 'lens_lang', c('lens_lang'))
      add_contrasts(m, tag, dv, 'lens_lang', 'item_type', c('item_type'))
      add_contrasts(m, tag, dv, 'item_type', 'lens_lang', c('lens_lang'))
      add_contrasts(m, tag, dv, 'prompt_lang', 'item_type', c('item_type'))
      add_contrasts(m, tag, dv, 'item_type', 'prompt_lang', c('prompt_lang'))
      add_contrasts(m, tag, dv, 'lens_lang', 'cell', c('prompt_lang', 'item_type'))
      add_contrasts(m, tag, dv, 'prompt_lang', 'cell', c('lens_lang', 'item_type'))
      add_joint(m, tag, dv, 'lens_lang', c('lens_lang'), 'prompt_lang:item_type')
      add_joint(m, tag, dv, 'prompt_lang', c('prompt_lang'), 'lens_lang:item_type')
      add_joint(m, tag, dv, 'item_type', c('item_type'), 'prompt_lang:lens_lang')
      add_cells(m, tag, dv, ~ prompt_lang * lens_lang * item_type)
    }
  }
}

bo <- read.csv('experiment/stats_mixed/data/blackout_exclusive.csv')
bo <- bo[bo$tag %in% unique(sel$tag), ]
bo$prompt_lang <- factor(bo$prompt_lang); bo$lens_lang <- factor(bo$lens_lang)
bo$item_type <- factor(bo$item_type); bo$item <- bo$item_key
bo$ang_excl <- asin(sqrt(pmin(pmax(bo$rate, 0), 1)))
bo$ang_alive <- asin(sqrt(pmin(pmax(bo$rate_alive, 0), 1)))
for (tag in unique(bo$tag)) {
  s <- bo[bo$tag == tag, ]
  for (dv in c('blackout_excl', 'blackout_alive')) {
    row <- sel[sel$tag == tag & sel$dv == dv, ]
    if (!nrow(row)) next
    resp <- if (dv == 'blackout_excl') 'ang_excl' else 'ang_alive'
    m <- fit_one(tag, dv, s, sprintf('%s ~ prompt_lang * lens_lang * item_type', resp),
                 row$final_random, 'item')
    if (is.null(m)) next
    for (f in c('lens_lang', 'prompt_lang', 'item_type'))
      add_contrasts(m, tag, dv, f, 'all', character(0))
    add_contrasts(m, tag, dv, 'lens_lang', 'prompt_lang', c('prompt_lang'))
    add_contrasts(m, tag, dv, 'prompt_lang', 'lens_lang', c('lens_lang'))
    add_contrasts(m, tag, dv, 'lens_lang', 'item_type', c('item_type'))
    add_contrasts(m, tag, dv, 'item_type', 'lens_lang', c('lens_lang'))
    add_contrasts(m, tag, dv, 'prompt_lang', 'item_type', c('item_type'))
    add_contrasts(m, tag, dv, 'item_type', 'prompt_lang', c('prompt_lang'))
    add_contrasts(m, tag, dv, 'lens_lang', 'cell', c('prompt_lang', 'item_type'))
    add_joint(m, tag, dv, 'lens_lang', c('lens_lang'), 'prompt_lang:item_type')
    add_joint(m, tag, dv, 'prompt_lang', c('prompt_lang'), 'lens_lang:item_type')
    add_joint(m, tag, dv, 'item_type', c('item_type'), 'prompt_lang:lens_lang')
    add_cells(m, tag, dv, ~ prompt_lang * lens_lang * item_type)
  }
}

ov <- read.csv('experiment/stats_mixed/data/overlap_long_stw.csv')
ov$sem_type <- factor(ov$sem_type, levels = c('cross', 'cross_ordered', 'identical', 'identical_ordered'))
ov$prompt <- factor(ov$prompt); ov$family <- factor(ov$family)
for (tag in unique(sel$tag[sel$dv == 'overlap'])) {
  s <- ov[ov$tag == tag, ]
  row <- sel[sel$tag == tag & sel$dv == 'overlap', ]
  m <- fit_one(tag, 'overlap', s, 'ang ~ sem_type * prompt * family',
               row$final_random, 'probe')
  if (is.null(m)) next
  for (f in c('sem_type', 'prompt', 'family'))
    add_contrasts(m, tag, 'overlap', f, 'all', character(0))
  add_contrasts(m, tag, 'overlap', 'sem_type', 'prompt', c('prompt'))
  add_contrasts(m, tag, 'overlap', 'sem_type', 'family', c('family'))
  add_contrasts(m, tag, 'overlap', 'prompt', 'sem_type', c('sem_type'))
  add_contrasts(m, tag, 'overlap', 'family', 'sem_type', c('sem_type'))
  add_contrasts(m, tag, 'overlap', 'prompt', 'family', c('family'))
  add_contrasts(m, tag, 'overlap', 'family', 'prompt', c('prompt'))
  add_contrasts(m, tag, 'overlap', 'sem_type', 'cell', c('prompt', 'family'))
  add_contrasts(m, tag, 'overlap', 'prompt', 'cell', c('sem_type', 'family'))
  add_joint(m, tag, 'overlap', 'family', c('family'), 'sem_type:prompt')
  add_joint(m, tag, 'overlap', 'prompt', c('prompt'), 'sem_type:family')
  add_joint(m, tag, 'overlap', 'sem_type', c('sem_type'), 'prompt:family')
  add_cells(m, tag, 'overlap', ~ sem_type * prompt * family)
}

write.csv(do.call(rbind, rows), 'experiment/stats_mixed/results/barr_contrasts.csv', row.names = FALSE)
write.csv(do.call(rbind, jtrows), 'experiment/stats_mixed/results/barr_simple_interactions.csv', row.names = FALSE)
write.csv(do.call(rbind, termrows), 'experiment/stats_mixed/results/barr_terms_selected.csv', row.names = FALSE)
write.csv(do.call(rbind, cmrows), 'experiment/stats_mixed/results/barr_cell_means.csv', row.names = FALSE)
cat('contrasts', length(rows), '; cells', length(cmrows), '\n')
