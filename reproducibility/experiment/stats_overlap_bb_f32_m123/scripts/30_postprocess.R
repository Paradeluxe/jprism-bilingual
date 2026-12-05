# 30_postprocess.R -- post-processing of the stacked beta-binomial overlap GLMM
# Reads per-tag posterior draws written by 20_batch_fit.R and produces the
# measure rates/contrasts/ordering/prompt-family tables plus LMM comparison.
suppressPackageStartupMessages({library(data.table); library(posterior)})
args_all <- commandArgs(trailingOnly = FALSE)
this <- sub("^--file=", "", args_all[grep("^--file=", args_all)])
work <- normalizePath(file.path(dirname(this), ".."))
source(file.path(work, "scripts", "bb_common.R"))

res_dir <- file.path(work, "results")
fits_dir <- file.path(work, "fits")
repo <- normalizePath(file.path(work, "..", ".."))

TAGS <- CORE_TAGS
labs <- setNames(bb_labeller(TAGS), TAGS)
PROMPTS <- c("en", "zh", "ru")
FAMS <- c("P1", "P3", "P4")

# ---- expected cell labels (CJ order, as produced by bb_grid / bb_rate_draws)
G <- bb_grid()
CELL <- as.data.table(G)[, cell := paste(measure, prompt_lang, item_type, sep = "|")]
EXPECTED <- CELL$cell
stopifnot(nrow(CELL) == 36)

# index arrays: cell index for (measure, prompt, family)
cell_idx <- array(NA_integer_, c(4, 3, 3),
                  dimnames = list(MEASURES, PROMPTS, FAMS))
for (k in seq_len(nrow(CELL))) {
  cell_idx[as.integer(CELL$measure[k]), CELL$prompt_lang[k], CELL$item_type[k]] <- k
}

load_tag <- function(tag, kind = "rates") {
  f <- file.path(fits_dir, paste0(kind, "_", labs[[tag]], ".rds"))
  if (!file.exists(f)) return(NULL)
  x <- readRDS(f)
  x <- as.matrix(x)
  if (ncol(x) != 36) stop("unexpected columns for ", tag, " ", kind)
  if (is.null(colnames(x)) || !identical(colnames(x), EXPECTED))
    stop("column label mismatch for ", tag, " ", kind)
  x
}

arr_of <- function(m) {  # draws x measure x prompt x family array
  a <- array(NA_real_, c(nrow(m), 4, 3, 3))
  for (mi in 1:4) for (pi in 1:3) for (fi in 1:3)
    a[, mi, pi, fi] <- m[, cell_idx[mi, pi, fi]]
  a
}

rate_mats <- list(); phi_mats <- list()
for (tag in TAGS) {
  m <- load_tag(tag, "rates")
  if (is.null(m)) { warning("missing rates for ", tag); next }
  rate_mats[[tag]] <- m
  pm <- suppressWarnings(tryCatch(load_tag(tag, "phi"), error = function(e) NULL))
  if (!is.null(pm)) phi_mats[[tag]] <- pm
}
cat("loaded rate draws for", length(rate_mats), "tags; phi for", length(phi_mats), "\n")
tags_have <- names(rate_mats)
D <- length(rate_mats[[1]])

# quantile helper
qs <- function(x) unname(quantile(x, c(.025, .5, .975), names = FALSE))
srow <- function(x, prefix = "") {
  q <- qs(x)
  setNames(data.table(mean = mean(x), lo = q[1], med = q[2], hi = q[3],
                      prob_gt0 = mean(x > 0)), paste0(prefix, c("mean", "lo", "med", "hi", "prob_gt0")))
}

# ===================== 1. measure rates =====================
rows <- list()
for (tag in tags_have) {
  a <- arr_of(rate_mats[[tag]])
  obs <- fread(file.path(res_dir, paste0("obs_cells_", labs[[tag]], ".csv")))
  obs_rate <- obs[, .(rate = sum(matches) / sum(total)), by = measure]
  for (mi in seq_along(MEASURES)) {
    x <- apply(a[, mi, , , drop = FALSE], 1, mean)  # equal weights over 9 cells
    q <- qs(100 * x)
    rows[[length(rows) + 1]] <- data.table(
      tag = tag, measure = MEASURES[mi],
      implied_rate_pp = round(100 * mean(x), 3),
      lo_pp = round(q[1], 3), med_pp = round(q[2], 3), hi_pp = round(q[3], 3),
      obs_rate_pp = round(100 * obs_rate[measure == MEASURES[mi], rate], 3))
  }
}
measure_rates <- rbindlist(rows)
fwrite(measure_rates, file.path(res_dir, "measure_rates.csv"))
cat("wrote measure_rates.csv\n")

# ===================== 2. measure pairwise + omnibus =====================
pairs <- combn(MEASURES, 2, simplify = FALSE)
pw <- list(); omn <- list()
for (tag in tags_have) {
  a <- arr_of(rate_mats[[tag]])
  # marginal rate draws per measure: D x 4
  R <- sapply(seq_along(MEASURES), function(mi) apply(a[, mi, , , drop = FALSE], 1, mean))
  colnames(R) <- MEASURES
  for (pr in pairs) {
    x <- 100 * (R[, pr[1]] - R[, pr[2]])
    q <- qs(x)
    pw[[length(pw) + 1]] <- data.table(
      tag = tag, contrast = paste(pr[1], "-", pr[2]), diff_pp = round(mean(x), 3),
      lo_pp = round(q[1], 3), med_pp = round(q[2], 3), hi_pp = round(q[3], 3),
      prob_gt0 = round(mean(x > 0), 3),
      prob_abs_gt_1pp = round(mean(abs(x) > 1), 3))
  }
  rg <- 100 * (apply(R, 1, max) - apply(R, 1, min))
  q <- qs(rg)
  vr <- apply(R, 1, var) * 10000
  omn[[length(omn) + 1]] <- data.table(
    tag = tag, range_pp = round(mean(rg), 3), range_lo = round(q[1], 3),
    range_hi = round(q[3], 3), prob_range_gt_1pp = round(mean(rg > 1), 3),
    prob_range_gt_5pp = round(mean(rg > 5), 3),
    var_pp2 = round(mean(vr), 3), var_lo = round(qs(vr)[1], 3),
    var_hi = round(qs(vr)[3], 3),
    prob_var_gt_1 = round(mean(vr > 1), 3))
}
measure_pairwise <- rbindlist(pw)
measure_omnibus <- rbindlist(omn)
fwrite(measure_pairwise, file.path(res_dir, "measure_pairwise.csv"))
fwrite(measure_omnibus, file.path(res_dir, "measure_omnibus.csv"))

# pooled: average of tag-level difference draws (equal tag weights)
pl <- list()
for (pr in pairs) {
  x <- 100 * rowMeans(sapply(tags_have, function(tag) {
    a <- arr_of(rate_mats[[tag]])
    R <- sapply(seq_along(MEASURES), function(mi) apply(a[, mi, , , drop = FALSE], 1, mean))
    colnames(R) <- MEASURES
    R[, pr[1]] - R[, pr[2]]
  }))
  q <- qs(x)
  tagmeans <- measure_pairwise[contrast == paste(pr[1], "-", pr[2]), diff_pp]
  pl[[length(pl) + 1]] <- data.table(
    contrast = paste(pr[1], "-", pr[2]), pooled_diff_pp = round(mean(x), 3),
    lo_pp = round(q[1], 3), med_pp = round(q[2], 3), hi_pp = round(q[3], 3),
    prob_gt0 = round(mean(x > 0), 3),
    n_tags = length(tags_have),
    n_tags_positive = sum(tagmeans > 0),
    n_tags_prob_gt_0.975 = sum(measure_pairwise[contrast == paste(pr[1], "-", pr[2]), prob_gt0] > 0.975),
    n_tags_prob_lt_0.025 = sum(measure_pairwise[contrast == paste(pr[1], "-", pr[2]), prob_gt0] < 0.025))
}
measure_pairwise_pooled <- rbindlist(pl)
fwrite(measure_pairwise_pooled, file.path(res_dir, "measure_pairwise_pooled.csv"))
cat("wrote measure_pairwise*.csv, measure_omnibus.csv\n")

# ===================== 3. ordering =====================
ord_tag <- list(); ord_cells <- list(); patterns <- list()
for (tag in tags_have) {
  a <- arr_of(rate_mats[[tag]])
  R <- sapply(seq_along(MEASURES), function(mi) apply(a[, mi, , , drop = FALSE], 1, mean))
  colnames(R) <- MEASURES
  top <- apply(R, 1, which.max)
  pt <- sapply(seq_along(MEASURES), function(mi) mean(top == mi))
  mean_rate <- colMeans(R)
  ord <- rank(-mean_rate, ties.method = "min")
  # posterior probability of each rank position
  rk_prob <- sapply(seq_along(MEASURES), function(mi) {
    tab <- table(factor(apply(-R, 1, rank, ties.method = "min")[, mi], levels = 1:4)) / nrow(R)
    as.numeric(tab)
  })
  for (mi in seq_along(MEASURES)) {
    ord_tag[[length(ord_tag) + 1]] <- data.table(
      tag = tag, measure = MEASURES[mi],
      rate_pp = round(100 * mean_rate[mi], 3), rank_point = ord[mi],
      prob_top = round(pt[mi], 3),
      prob_rank1 = round(rk_prob[1, mi], 3), prob_rank2 = round(rk_prob[2, mi], 3),
      prob_rank3 = round(rk_prob[3, mi], 3), prob_rank4 = round(rk_prob[4, mi], 3))
  }
  # per-cell ordering
  for (pi in seq_along(PROMPTS)) for (fi in seq_along(FAMS)) {
    Rc <- a[, , pi, fi]  # D x 4
    topc <- apply(Rc, 1, which.max)
    meanrc <- colMeans(Rc)
    ordc <- rank(-meanrc, ties.method = "min")
    for (mi in seq_along(MEASURES)) {
      ord_cells[[length(ord_cells) + 1]] <- data.table(
        tag = tag, prompt_lang = PROMPTS[pi], item_type = FAMS[fi],
        measure = MEASURES[mi], rate_pp = round(100 * meanrc[mi], 3),
        rank_point = ordc[mi], prob_top = round(mean(topc == mi), 3))
    }
    patterns[[length(patterns) + 1]] <- data.table(
      tag = tag, prompt_lang = PROMPTS[pi], item_type = FAMS[fi],
      pattern = paste(MEASURES[order(-meanrc)], collapse = ">"),
      n_draws_modal = sum(apply(-Rc, 1, function(z) paste(MEASURES[order(z)], collapse = ">")) ==
                            paste(MEASURES[order(-meanrc)], collapse = ">")))
  }
}
ordering_by_tag <- rbindlist(ord_tag)
ordering_cells <- rbindlist(ord_cells)
ranking_patterns <- rbindlist(patterns)
fwrite(ordering_by_tag, file.path(res_dir, "ordering_by_tag.csv"))
fwrite(ordering_cells, file.path(res_dir, "ordering_cells.csv"))
fwrite(ranking_patterns, file.path(res_dir, "ranking_patterns.csv"))

# summarize ordering
summ <- ordering_by_tag[, .(
  n_tags_rank1 = sum(rank_point == 1),
  n_tags_prob_top_gt_0.5 = sum(prob_top > 0.5),
  n_tags_prob_top_gt_0.95 = sum(prob_top > 0.95),
  mean_prob_top = round(mean(prob_top), 3),
  mean_rate_pp = round(mean(rate_pp), 3)), by = measure]
cellsumm <- ordering_cells[, .(
  n_cells_rank1 = sum(rank_point == 1),
  n_cells_prob_top_gt_0.5 = sum(prob_top > 0.5),
  mean_prob_top = round(mean(prob_top), 3),
  mean_rate_pp = round(mean(rate_pp), 3)), by = measure]
ordering_summary <- merge(summ, cellsumm, by = "measure", all = TRUE)
fwrite(ordering_summary, file.path(res_dir, "ordering_summary.csv"))

# pairwise directional ordering: how often does A exceed B across tags/cells
pw_ord <- list()
for (pr in pairs) {
  mi1 <- match(pr[1], MEASURES); mi2 <- match(pr[2], MEASURES)
  tag_means <- numeric(0); tag_points <- integer(0)
  cell_means <- numeric(0); cell_points <- integer(0)
  for (tag in tags_have) {
    a <- arr_of(rate_mats[[tag]])
    R <- sapply(seq_along(MEASURES), function(mi) apply(a[, mi, , , drop = FALSE], 1, mean))
    tag_means <- c(tag_means, mean(R[, mi1] > R[, mi2]))
    tag_points <- c(tag_points, as.integer(mean(R[, mi1]) > mean(R[, mi2])))
    for (pi in seq_along(PROMPTS)) for (fi in seq_along(FAMS)) {
      Rc <- a[, , pi, fi]
      cell_means <- c(cell_means, mean(Rc[, mi1] > Rc[, mi2]))
      cell_points <- c(cell_points, as.integer(mean(Rc[, mi1]) > mean(Rc[, mi2])))
    }
  }
  pw_ord[[length(pw_ord) + 1]] <- data.table(
    pair = paste(pr[1], ">", pr[2]),
    n_tags_point = sum(tag_points == 1),
    n_tags_prob_gt_0.5 = sum(tag_means > 0.5),
    mean_prob = round(mean(tag_means), 3),
    n_cells_point = sum(cell_points == 1),
    n_cells_total = length(cell_points),
    mean_prob_cells = round(mean(cell_means), 3))
}
ordering_pairwise <- rbindlist(pw_ord)
fwrite(ordering_pairwise, file.path(res_dir, "ordering_pairwise.csv"))
cat("wrote ordering_*.csv\n")

# ===================== 4. sampling diagnostics =====================
dfiles <- c(list.files(res_dir, pattern = "^diag_prod.*csv$", full.names = TRUE),
            list.files(res_dir, pattern = "^diag_canary.*csv$", full.names = TRUE))
if (length(dfiles)) {
  diags <- rbindlist(lapply(dfiles, fread), fill = TRUE)
  diags <- unique(diags, by = "tag")
  fwrite(diags, file.path(res_dir, "diagnostics_all.csv"))
  cat("wrote diagnostics_all.csv (", nrow(diags), " tags )\n")
}

# ===================== 5. phi by measure =====================
rows <- list()
for (tag in names(phi_mats)) {
  pm <- phi_mats[[tag]]
  for (mi in seq_along(MEASURES)) {
    # phi rows only depend on measure; take the first cell for that measure
    colm <- which(CELL$measure == MEASURES[mi])[1]
    x <- pm[, colm]
    q <- qs(x)
    rows[[length(rows) + 1]] <- data.table(
      tag = tag, measure = MEASURES[mi],
      phi_mean = round(mean(x), 1), phi_lo = round(q[1], 1),
      phi_med = round(q[2], 1), phi_hi = round(q[3], 1),
      icc_mean = round(mean(1 / (x + 1)), 4))
  }
}
phi_by_measure <- rbindlist(rows)
# with a constant-phi model all measures share one phi: collapse to one row per tag
phi_by_tag <- phi_by_measure[, .(n_measures = uniqueN(phi_mean),
                                 phi_mean = mean(phi_mean), phi_lo = min(phi_lo),
                                 phi_med = mean(phi_med), phi_hi = max(phi_hi),
                                 icc_mean = mean(icc_mean)), by = tag]
phi_by_measure[, phi_mode := fifelse(phi_by_tag$n_measures[match(tag, phi_by_tag$tag)] == 1,
                                     "constant", "measure-specific")]
fwrite(phi_by_measure, file.path(res_dir, "phi_by_measure.csv"))
fwrite(phi_by_tag, file.path(res_dir, "phi_by_tag.csv"))
cat("wrote phi_by_measure.csv, phi_by_tag.csv\n")

# ===================== 6. observed descriptives =====================
raw <- fread(data_file(work))
raw <- raw[tag %in% TAGS]
obs_long <- rbindlist(lapply(MEASURES, function(m) {
  data.table(tag = raw$tag, prompt_lang = raw$prompt_lang, item_type = raw$item_type,
             measure = m, matches = raw[[paste0(m, "_stw")]],
             total = raw[[paste0(m, "_stw_den")]])
}))
obs_summary <- obs_long[, .(matches = sum(matches), total = sum(total),
                            rate = sum(matches) / sum(total), n = .N),
                        by = .(tag, measure, prompt_lang, item_type)]
fwrite(obs_summary, file.path(res_dir, "observed_rates.csv"))
cat("wrote observed_rates.csv\n")

# ===================== 7. posterior predictive check aggregate =====================
pcfiles <- list.files(res_dir, pattern = "^ppcheck_.*csv$", full.names = TRUE)
pcfiles <- pcfiles[!grepl("pilot|pooled|all", basename(pcfiles))]
if (length(pcfiles)) {
  ppc <- rbindlist(lapply(pcfiles, fread), fill = TRUE)
  fwrite(ppc, file.path(res_dir, "ppcheck_all.csv"))
  agg <- ppc[, .(n_tags = .N,
                 obs_mean = round(mean(obs_mean), 3), pred_mean = round(mean(pred_mean), 3),
                 obs_var = round(mean(obs_var), 1), pred_var = round(mean(pred_var_mean), 1),
                 obs_zero_frac = round(mean(obs_zero_frac), 4),
                 pred_zero_frac = round(mean(pred_zero_frac), 4),
                 obs_q99 = round(mean(obs_q99), 2), pred_q99 = round(mean(pred_q99_mean), 2)),
             by = measure]
  fwrite(agg, file.path(res_dir, "ppcheck_pooled.csv"))
  cat("wrote ppcheck_all.csv, ppcheck_pooled.csv\n")
}
