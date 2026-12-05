# Merge per-tag worker outputs (per_tag/) into the consolidated bayes_*.csv
# files used by compare_bayes.R, and write a run summary.
.args <- commandArgs(trailingOnly = FALSE)
.script <- sub("^--file=", "", .args[grepl("^--file=", .args)][1])
source(file.path(dirname(normalizePath(.script)), "bayes_common.R"))

PER <- file.path(OUT, "per_tag")
stopifnot(dir.exists(PER))

rd <- function(p) if (file.exists(p)) read.csv(p, stringsAsFactors = FALSE) else NULL
collect <- function(suffix) {
  files <- file.path(PER, paste0(TAGS, "_", suffix, ".csv"))
  files <- files[file.exists(files)]
  if (!length(files)) return(NULL)
  do.call(rbind, lapply(files, rd))
}

parts <- list(
  bayes_diagnostics.csv = collect("diagnostics"),
  bayes_fixed.csv = collect("fixed"),
  bayes_random.csv = collect("random"),
  bayes_cells.csv = collect("cells"),
  bayes_marginal_rates.csv = collect("marginal_rates"),
  bayes_contrasts.csv = collect("contrasts"))

# fixed-effect-only and random-effect-only convergence summaries
if (!is.null(parts$bayes_fixed.csv) && !is.null(parts$bayes_diagnostics.csv)) {
  fx <- parts$bayes_fixed.csv
  fe <- aggregate(cbind(Rhat, Bulk_ESS, Tail_ESS) ~ tag, data = fx, FUN = function(x)
    c(max = max(x, na.rm = TRUE), min = min(x, na.rm = TRUE)))
  fstat <- data.frame(
    tag = fe$tag,
    fixed_max_rhat = fe$Rhat[, "max"],
    fixed_min_ess = fe$Bulk_ESS[, "min"],
    fixed_min_tail_ess = fe$Tail_ESS[, "min"],
    stringsAsFactors = FALSE)
  rn <- parts$bayes_random.csv
  re <- aggregate(cbind(Rhat, Bulk_ESS, Tail_ESS) ~ tag, data = rn, FUN = function(x)
    c(max = max(x, na.rm = TRUE), min = min(x, na.rm = TRUE)))
  rstat <- data.frame(
    tag = re$tag,
    random_max_rhat = re$Rhat[, "max"],
    random_min_ess = re$Bulk_ESS[, "min"],
    random_min_tail_ess = re$Tail_ESS[, "min"],
    stringsAsFactors = FALSE)
  parts$bayes_diagnostics.csv <- merge(parts$bayes_diagnostics.csv,
                                       merge(fstat, rstat, by = "tag", all = TRUE),
                                       by = "tag", all.x = TRUE)
}
for (nm in names(parts)) {
  if (!is.null(parts[[nm]])) {
    write.csv(parts[[nm]], file.path(OUT, nm), row.names = FALSE)
    cat("wrote", nm, nrow(parts[[nm]]), "rows\n")
  } else cat("MISSING:", nm, "\n")
}

draws <- list.files(PER, pattern = "^draws_cells_.*\\.rds$", full.names = TRUE)
for (f in draws) {
  to <- file.path(OUT, basename(f))
  if (!file.exists(to)) file.copy(f, to)
}
cat("copied", length(draws), "draws files\n")

fail_files <- list.files(PER, pattern = "_fail\\.csv$", full.names = TRUE)
if (length(fail_files)) {
  fails <- do.call(rbind, lapply(fail_files, rd))
  write.csv(fails, file.path(OUT, "bayes_failures.csv"), row.names = FALSE)
  cat("failures:\n"); print(fails)
} else if (file.exists(file.path(OUT, "bayes_failures.csv"))) {
  file.remove(file.path(OUT, "bayes_failures.csv"))
}

status_files <- list.files(PER, pattern = "_status\\.csv$", full.names = TRUE)
if (length(status_files)) {
  st <- do.call(rbind, lapply(status_files, rd))
  st <- st[match(TAGS[TAGS %in% st$tag], st$tag), ]
  write.csv(st, file.path(OUT, "bayes_status.csv"), row.names = FALSE)
  lines <- c(paste("tags fitted:", sum(st$status == "OK"), "/", nrow(st)),
             sprintf("%-13s %-7s secs=%-7s div=%-4s rhat_max=%-8s ess_min=%-8s",
                     st$tag, st$status, round(st$seconds, 1), st$divergences,
                     signif(st$rhat_max_all, 4), signif(st$ess_bulk_min, 4)))
  writeLines(lines, file.path(OUT, "bayes_run_summary.txt"))
  cat(paste(lines, collapse = "\n"), "\n")
}

cat("MERGE DONE\n")
