suppressMessages({library(data.table); library(posterior)})
work <- 'experiment/stats_overlap_bb_f32_m123'
fits <- list.files(file.path(work,'fits'), pattern='^rates_', full.names=TRUE)
rows <- list(); cellrows <- list()
for (f in fits) {
  lab <- sub('^rates_','',sub('[.]rds$','',basename(f)))
  a <- readRDS(f)
  cn <- colnames(a); sp <- strsplit(cn, '[|]')
  meas <- sapply(sp, function(z) z[1]); prompt <- sapply(sp, function(z) z[2]); typ <- sapply(sp, function(z) z[3])
  for (m in c('m1','m2','m3')) {
    idx <- which(meas==m); rate <- rowMeans(a[,idx,drop=FALSE])
    q <- quantile(rate, c(.025,.5,.975))
    rows[[length(rows)+1]] <- data.table(tag=lab, measure=m, mean=mean(rate), median=q[2], l95=q[1], u95=q[3])
  }
  for (i in 1:9) {
    cols <- sapply(c('m1','m2','m3'), function(m) which(meas==m & prompt==prompt[i] & typ==typ[i]))
    rr <- a[,cols,drop=FALSE]; colnames(rr) <- c('m1','m2','m3')
    top <- apply(rr,1,which.max); probs <- sapply(1:3, function(j) mean(top==j))
    cellrows[[length(cellrows)+1]] <- data.table(tag=lab, prompt=prompt[i], item_type=typ[i],
       p_m1_top=probs[1], p_m2_top=probs[2], p_m3_top=probs[3],
       mean_m1=mean(rr[,1]), mean_m2=mean(rr[,2]), mean_m3=mean(rr[,3]))
  }
}
S <- rbindlist(rows); C <- rbindlist(cellrows)
fwrite(S, file.path(work,'results','overlap_m123_measure_rates.csv'))
fwrite(C, file.path(work,'results','overlap_m123_cells.csv'))
print(S[, .(tag, measure, mean=round(100*mean,2), l95=round(100*l95,2), u95=round(100*u95,2))])
cat('\ncell m1 top all:\n'); print(C[, .(p_m1_top=min(p_m1_top), n=.N), by=tag])
