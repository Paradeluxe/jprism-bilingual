# 31_prompt_family.R -- prompt x family effects within each measure, and
# measure x prompt / measure x family interactions on the logit scale.
suppressPackageStartupMessages({library(data.table)})
args_all <- commandArgs(trailingOnly = FALSE)
this <- sub("^--file=", "", args_all[grep("^--file=", args_all)])
work <- normalizePath(file.path(dirname(this), ".."))
source(file.path(work, "scripts", "bb_common.R"))

res_dir <- file.path(work, "results")
fits_dir <- file.path(work, "fits")
TAGS <- CORE_TAGS
labs <- setNames(bb_labeller(TAGS), TAGS)
PROMPTS <- c("en", "zh", "ru")
FAMS <- c("P1", "P3", "P4")

G <- bb_grid()
CELL <- as.data.table(G)[, cell := paste(measure, prompt_lang, item_type, sep = "|")]
cell_idx <- array(NA_integer_, c(4, 3, 3), dimnames = list(MEASURES, PROMPTS, FAMS))
for (k in seq_len(nrow(CELL)))
  cell_idx[as.integer(CELL$measure[k]), CELL$prompt_lang[k], CELL$item_type[k]] <- k

arr_of <- function(m) {
  a <- array(NA_real_, c(nrow(m), 4, 3, 3),
             dimnames = list(NULL, MEASURES, PROMPTS, FAMS))
  for (mi in 1:4) for (pi in 1:3) for (fi in 1:3) a[, mi, pi, fi] <- m[, cell_idx[mi, pi, fi]]
  a
}

rate_mats <- list()
for (tag in TAGS) {
  f <- file.path(fits_dir, paste0("rates_", labs[[tag]], ".rds"))
  if (file.exists(f)) rate_mats[[tag]] <- readRDS(f)
}
tags_have <- names(rate_mats)
cat("loaded", length(tags_have), "tags\n")
if (!length(tags_have)) quit(status = 1)

qs <- function(x) unname(quantile(x, c(.025, .5, .975), names = FALSE))
mk <- function(x) {
  q <- qs(x)
  list(mean = mean(x), lo = q[1], med = q[2], hi = q[3], prob_gt0 = mean(x > 0))
}
pp_pairs <- list(c("en", "zh"), c("en", "ru"), c("zh", "ru"))
fam_pairs <- list(c("P1", "P3"), c("P1", "P4"), c("P3", "P4"))

rows <- list(); omn <- list(); xrows <- list(); xomn <- list()
for (tag in tags_have) {
  a <- arr_of(rate_mats[[tag]])
  eta <- qlogis(a)
  for (mi in seq_along(MEASURES)) {
    m <- MEASURES[mi]

    # ---- prompt effects within the measure (pp): averaged over families
    for (pr in pp_pairs) {
      d <- a[, mi, pr[1], ] - a[, mi, pr[2], ]
      x <- 100 * rowMeans(d)
      s <- mk(x)
      rows[[length(rows) + 1]] <- data.table(
        tag = tag, measure = m, scope = "prompt_overall",
        contrast = paste(pr[1], "-", pr[2]), effect_scale = "pp",
        mean = round(s$mean, 3), lo = round(s$lo, 3), med = round(s$med, 3),
        hi = round(s$hi, 3), prob_gt0 = round(s$prob_gt0, 3), exp_effect = NA_real_)
      for (fi in seq_along(FAMS)) {
        xf <- 100 * d[, fi]
        sf <- mk(xf)
        rows[[length(rows) + 1]] <- data.table(
          tag = tag, measure = m, scope = "prompt_within_family",
          contrast = paste0(pr[1], "-", pr[2], " @ ", FAMS[fi]), effect_scale = "pp",
          mean = round(sf$mean, 3), lo = round(sf$lo, 3), med = round(sf$med, 3),
          hi = round(sf$hi, 3), prob_gt0 = round(sf$prob_gt0, 3), exp_effect = NA_real_)
      }
    }

    # ---- prompt omnibus: range across the three prompt marginal rates
    rp <- 100 * (apply(a[, mi, , ], 1, max) - apply(a[, mi, , ], 1, min))
    q <- qs(rp)
    omn[[length(omn) + 1]] <- data.table(
      tag = tag, measure = m, range_pp = round(mean(rp), 3),
      range_lo = round(q[1], 3), range_hi = round(q[3], 3),
      prob_range_gt_0.5pp = round(mean(rp > 0.5), 3),
      prob_range_gt_1pp = round(mean(rp > 1), 3))

    # ---- family effects (pp): averaged over prompts
    for (fp in fam_pairs) {
      d <- a[, mi, , fp[1]] - a[, mi, , fp[2]]
      x <- 100 * rowMeans(d)
      s <- mk(x)
      rows[[length(rows) + 1]] <- data.table(
        tag = tag, measure = m, scope = "family_overall",
        contrast = paste(fp[1], "-", fp[2]), effect_scale = "pp",
        mean = round(s$mean, 3), lo = round(s$lo, 3), med = round(s$med, 3),
        hi = round(s$hi, 3), prob_gt0 = round(s$prob_gt0, 3), exp_effect = NA_real_)
    }

    # ---- prompt x family interaction within the measure
    mx <- NULL
    for (pr in pp_pairs) for (fp in fam_pairs) {
      d <- (eta[, mi, pr[1], fp[1]] - eta[, mi, pr[2], fp[1]]) -
        (eta[, mi, pr[1], fp[2]] - eta[, mi, pr[2], fp[2]])
      s <- mk(d)
      rows[[length(rows) + 1]] <- data.table(
        tag = tag, measure = m, scope = "interaction_logit",
        contrast = paste0(pr[1], "-", pr[2], " x ", fp[1], "-", fp[2]),
        effect_scale = "logit", mean = round(s$mean, 3), lo = round(s$lo, 3),
        med = round(s$med, 3), hi = round(s$hi, 3),
        prob_gt0 = round(s$prob_gt0, 3), exp_effect = round(exp(s$mean), 3))
      dp <- 100 * ((a[, mi, pr[1], fp[1]] - a[, mi, pr[2], fp[1]]) -
                     (a[, mi, pr[1], fp[2]] - a[, mi, pr[2], fp[2]]))
      sp <- mk(dp)
      rows[[length(rows) + 1]] <- data.table(
        tag = tag, measure = m, scope = "interaction_pp",
        contrast = paste0(pr[1], "-", pr[2], " x ", fp[1], "-", fp[2]),
        effect_scale = "pp", mean = round(sp$mean, 3), lo = round(sp$lo, 3),
        med = round(sp$med, 3), hi = round(sp$hi, 3),
        prob_gt0 = round(sp$prob_gt0, 3), exp_effect = NA_real_)
      mx <- if (is.null(mx)) abs(d) else pmax(mx, abs(d))
    }
    q <- qs(mx)
    xomn[[length(xomn) + 1]] <- data.table(
      tag = tag, measure = m, max_abs_interaction_logit = round(mean(mx), 3),
      lo = round(q[1], 3), hi = round(q[3], 3),
      prob_gt_0.25 = round(mean(mx > 0.25), 3),
      prob_gt_0.5 = round(mean(mx > 0.5), 3))
  }

  # ---- cross-measure interactions on the logit scale
  for (pr in pp_pairs) {
    delta <- sapply(seq_along(MEASURES), function(mi)
      rowMeans(eta[, mi, pr[1], , drop = FALSE] - eta[, mi, pr[2], , drop = FALSE]))
    colnames(delta) <- MEASURES
    for (i in 1:3) for (j in (i + 1):4) {
      d <- delta[, i] - delta[, j]
      s <- mk(d)
      xrows[[length(xrows) + 1]] <- data.table(
        kind = "prompt", tag = tag, measure_a = MEASURES[i], measure_b = MEASURES[j],
        contrast = paste(pr[1], "-", pr[2]), mean_logit = round(s$mean, 3),
        lo = round(s$lo, 3), hi = round(s$hi, 3),
        prob_gt0 = round(s$prob_gt0, 3), exp_ratio = round(exp(s$mean), 3))
    }
  }
  for (fp in fam_pairs) {
    delta <- sapply(seq_along(MEASURES), function(mi)
      rowMeans(eta[, mi, , fp[1], drop = FALSE] - eta[, mi, , fp[2], drop = FALSE]))
    colnames(delta) <- MEASURES
    for (i in 1:3) for (j in (i + 1):4) {
      d <- delta[, i] - delta[, j]
      s <- mk(d)
      xrows[[length(xrows) + 1]] <- data.table(
        kind = "family", tag = tag, measure_a = MEASURES[i], measure_b = MEASURES[j],
        contrast = paste(fp[1], "-", fp[2]), mean_logit = round(s$mean, 3),
        lo = round(s$lo, 3), hi = round(s$hi, 3),
        prob_gt0 = round(s$prob_gt0, 3), exp_ratio = round(exp(s$mean), 3))
    }
  }

  # cross-measure interaction omnibus
  mx2 <- NULL
  for (pr in pp_pairs) {
    delta <- sapply(seq_along(MEASURES), function(mi)
      rowMeans(eta[, mi, pr[1], , drop = FALSE] - eta[, mi, pr[2], , drop = FALSE]))
    cur <- apply(delta, 1, function(z) max(combn(z, 2, function(w) abs(w[1] - w[2]))))
    mx2 <- if (is.null(mx2)) cur else pmax(mx2, cur)
  }
  for (fp in fam_pairs) {
    delta <- sapply(seq_along(MEASURES), function(mi)
      rowMeans(eta[, mi, , fp[1], drop = FALSE] - eta[, mi, , fp[2], drop = FALSE]))
    cur <- apply(delta, 1, function(z) max(combn(z, 2, function(w) abs(w[1] - w[2]))))
    mx2 <- pmax(mx2, cur)
  }
  q <- qs(mx2)
  xomn[[length(xomn) + 1]] <- data.table(
    tag = tag, measure = "cross_measure", max_abs_interaction_logit = round(mean(mx2), 3),
    lo = round(q[1], 3), hi = round(q[3], 3),
    prob_gt_0.25 = round(mean(mx2 > 0.25), 3),
    prob_gt_0.5 = round(mean(mx2 > 0.5), 3))
}

prompt_family_effects <- rbindlist(rows)
fwrite(prompt_family_effects, file.path(res_dir, "prompt_family_effects.csv"))
fwrite(rbindlist(xomn), file.path(res_dir, "interaction_omnibus.csv"))
fwrite(rbindlist(xrows), file.path(res_dir, "measure_interaction_logit.csv"))
cat("wrote prompt_family_effects.csv, interaction_omnibus.csv, measure_interaction_logit.csv\n")

pm <- prompt_family_effects[, .(
  n_tags = .N,
  mean_effect = round(mean(mean), 3),
  median_effect = round(median(mean), 3),
  n_tags_positive = sum(mean > 0),
  n_tags_sig = sum(lo > 0 | hi < 0),
  min_mean = round(min(mean), 3), max_mean = round(max(mean), 3)),
  by = .(measure, scope, contrast)]
fwrite(pm, file.path(res_dir, "prompt_family_tagsummary.csv"))

im <- rbindlist(xrows)
ix <- im[, .(
  n_tags = .N, mean_logit = round(mean(mean_logit), 3),
  n_tags_positive = sum(mean_logit > 0),
  n_tags_sig = sum(lo > 0 | hi < 0)),
  by = .(kind, measure_a, measure_b, contrast)]
fwrite(ix, file.path(res_dir, "measure_interaction_tagsummary.csv"))
cat("wrote prompt_family_tagsummary.csv, measure_interaction_tagsummary.csv\n")
