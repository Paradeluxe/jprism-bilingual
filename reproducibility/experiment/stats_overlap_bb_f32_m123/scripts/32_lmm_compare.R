# 32_lmm_compare.R -- compare the stacked beta-binomial GLMM with the per-measure
# arcsine LMM results in experiment/stats_mixed/results/.
suppressPackageStartupMessages({library(data.table)})
args_all <- commandArgs(trailingOnly = FALSE)
this <- sub("^--file=", "", args_all[grep("^--file=", args_all)])
work <- normalizePath(file.path(dirname(this), ".."))
source(file.path(work, "scripts", "bb_common.R"))

res_dir <- file.path(work, "results")
fits_dir <- file.path(work, "fits")
repo <- normalizePath(file.path(work, "..", ".."))
lmm_dir <- normalizePath(file.path(repo, "experiment", "stats_mixed", "results"))
TAGS <- CORE_TAGS
labs <- setNames(bb_labeller(TAGS), TAGS)
PROMPTS <- c("en", "zh", "ru")
FAMS <- c("P1", "P3", "P4")
pp_pairs <- list(c("en", "ru"), c("en", "zh"), c("ru", "zh"))

# ---- BB draws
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
qs <- function(x) unname(quantile(x, c(.025, .5, .975), names = FALSE))

rate_mats <- list()
for (tag in TAGS) {
  f <- file.path(fits_dir, paste0("rates_", labs[[tag]], ".rds"))
  if (file.exists(f)) rate_mats[[tag]] <- readRDS(f)
}
tags_have <- names(rate_mats)

raw <- fread(data_file(work))
raw <- raw[tag %in% TAGS]
pobs <- rbindlist(lapply(MEASURES, function(m) {
  raw[, .(rate = sum(get(paste0(m, "_stw"))) / sum(get(paste0(m, "_stw_den")))), by = tag][
    , measure := m]
}))
pobs[, tag_measure := paste(tag, measure)]

# ---- BB prompt effects per tag x measure x contrast
bb <- list()
for (tag in tags_have) {
  a <- arr_of(rate_mats[[tag]])
  eta <- qlogis(a)
  for (mi in seq_along(MEASURES)) {
    for (pr in pp_pairs) {
      d <- a[, mi, pr[1], ] - a[, mi, pr[2], ]
      x <- 100 * rowMeans(d)
      q <- qs(x)
      dl <- rowMeans(eta[, mi, pr[1], , drop = FALSE] - eta[, mi, pr[2], , drop = FALSE])
      bb[[length(bb) + 1]] <- data.table(
        tag = tag, measure = MEASURES[mi], contrast = paste(pr[1], "-", pr[2]),
        bb_diff_pp = mean(x), bb_lo = q[1], bb_hi = q[3],
        bb_prob_gt0 = mean(x > 0), bb_logit = mean(dl),
        bb_sig = (q[1] > 0 | q[3] < 0))
    }
  }
}
bb <- rbindlist(bb)
bb[, contrast := gsub("\\s*-\\s*", "-", contrast)]

# ---- LMM prompt contrasts
lmm <- fread(file.path(lmm_dir, "overlap_lmm_pair.csv"))
lmm[, contrast := trimws(gsub("\\s*-\\s*", "-", contrast))]
setnames(lmm, c("estimate", "p"), c("lmm_arcsin_est", "lmm_p"))
lmm[, lmm_sig := lmm_p < 0.05]

cmp <- merge(bb, lmm[, .(tag, measure = dv, contrast, lmm_arcsin_est, lmm_p, lmm_sig)],
             by = c("tag", "measure", "contrast"), all.x = TRUE)
cmp <- merge(cmp, pobs[, .(tag, measure, pbar = rate)],
             by = c("tag", "measure"), all.x = TRUE)
cmp[, approx_lmm_pp := 100 * lmm_arcsin_est * 2 * sqrt(pbar * (1 - pbar))]
cmp[, sign_agree := sign(bb_diff_pp) == sign(lmm_arcsin_est)]
cmp[, sig_cat := fifelse(bb_sig & lmm_sig, "both_sig",
                         fifelse(bb_sig & !lmm_sig, "bb_only",
                                 fifelse(!bb_sig & lmm_sig, "lmm_only", "neither")))]
fwrite(cmp, file.path(res_dir, "lmm_vs_bb_prompt.csv"))

agree <- cmp[!is.na(lmm_p), .(
  n = .N,
  sign_agree_rate = round(mean(sign_agree, na.rm = TRUE), 3),
  both_sig = sum(sig_cat == "both_sig"),
  bb_only = sum(sig_cat == "bb_only"),
  lmm_only = sum(sig_cat == "lmm_only"),
  neither = sum(sig_cat == "neither"),
  spearman_pp = round(suppressWarnings(cor(bb_diff_pp, approx_lmm_pp, method = "spearman",
                                            use = "complete.obs")), 3),
  mean_abs_gap_pp = round(mean(abs(bb_diff_pp - approx_lmm_pp), na.rm = TRUE), 3),
  max_abs_gap_pp = round(max(abs(bb_diff_pp - approx_lmm_pp), na.rm = TRUE), 3)),
  by = measure]
agree_all <- cmp[!is.na(lmm_p), .(
  measure = "all",
  n = .N,
  sign_agree_rate = round(mean(sign_agree, na.rm = TRUE), 3),
  both_sig = sum(sig_cat == "both_sig"),
  bb_only = sum(sig_cat == "bb_only"),
  lmm_only = sum(sig_cat == "lmm_only"),
  neither = sum(sig_cat == "neither"),
  spearman_pp = round(suppressWarnings(cor(bb_diff_pp, approx_lmm_pp, method = "spearman",
                                            use = "complete.obs")), 3),
  mean_abs_gap_pp = round(mean(abs(bb_diff_pp - approx_lmm_pp), na.rm = TRUE), 3),
  max_abs_gap_pp = round(max(abs(bb_diff_pp - approx_lmm_pp), na.rm = TRUE), 3))]
agree <- rbind(agree, agree_all)
fwrite(agree, file.path(res_dir, "lmm_agreement_summary.csv"))
cat("wrote lmm_vs_bb_prompt.csv, lmm_agreement_summary.csv\n")

# ---- omnibus effect comparison (prompt main, item_type main, interaction)
tests <- fread(file.path(lmm_dir, "overlap_lmm_tests.csv"))
wide <- dcast(tests, tag + dv ~ effect, value.var = c("p", "converged"))
setnames(wide, "p_prompt_lang", "lmm_p_prompt")
setnames(wide, "p_item_type", "lmm_p_family")
setnames(wide, "p_prompt_lang:item_type", "lmm_p_interaction")
cat("wide columns:", paste(names(wide), collapse = " | "), "\n")

# BB within-measure prompt evidence: all three prompt contrasts exclude 0?
bbp <- bb[, .(bb_prompt_all_sig = all(bb_sig), bb_prompt_any_sig = any(bb_sig),
              bb_n_sig = sum(bb_sig)), by = .(tag, measure)]
# BB within-measure interaction evidence
io <- fread(file.path(res_dir, "interaction_omnibus.csv"))
io <- io[measure != "cross_measure"]
io[, bb_interaction_sig := prob_gt_0.25 >= 0.95]

eff <- merge(bbp[, .(tag, measure, bb_prompt_all_sig, bb_prompt_any_sig, bb_n_sig)],
             io[, .(tag, measure, max_abs_interaction_logit, prob_gt_0.25, bb_interaction_sig)],
             by = c("tag", "measure"), all.x = TRUE)
eff <- merge(eff, wide[, .(tag, measure = dv, lmm_p_prompt, lmm_p_family,
                           lmm_p_interaction, converged_prompt_lang)],
             by = c("tag", "measure"), all.x = TRUE)
fwrite(eff, file.path(res_dir, "lmm_vs_bb_effect_tests.csv"))

crosstab <- function(a, b) {
  tab <- table(factor(a, c(FALSE, TRUE)), factor(b, c(FALSE, TRUE)))
  data.table(bb_yes_lmm_yes = tab["TRUE", "TRUE"], bb_yes_lmm_no = tab["TRUE", "FALSE"],
             bb_no_lmm_yes = tab["FALSE", "TRUE"], bb_no_lmm_no = tab["FALSE", "FALSE"],
             n_na_lmm = sum(is.na(b)))
}
ct_prompt <- crosstab(eff$bb_prompt_all_sig, eff$lmm_p_prompt < 0.05)
ct_prompt[, effect := "prompt_lang"]
ct_inter <- crosstab(eff$bb_interaction_sig, eff$lmm_p_interaction < 0.05)
ct_inter[, effect := "prompt_x_family"]
ct_all <- rbind(ct_prompt, ct_inter, fill = TRUE)
fwrite(ct_all, file.path(res_dir, "lmm_effect_concordance.csv"))
cat("wrote lmm_vs_bb_effect_tests.csv, lmm_effect_concordance.csv\n")

# ---- how often does the LMM prompt direction match BB, per measure (sign only)
sgn <- cmp[!is.na(lmm_p), .(n = .N, agree = sum(sign_agree),
                            frac = round(mean(sign_agree), 3)), by = measure]
print(sgn)
cat("done\n")
