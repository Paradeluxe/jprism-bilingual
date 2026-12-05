suppressMessages({library(data.table)})
work <- 'experiment/stats_overlap_bb_f32_m123'; fits <- list.files(file.path(work,'fits'),pattern='^rates_',full.names=TRUE)
rows <- list()
for (f in fits) {
 lab <- sub('^rates_','',sub('[.]rds$','',basename(f))); a <- readRDS(f); cn <- colnames(a); sp <- strsplit(cn,'[|]')
 meas <- sapply(sp,function(z) z[1])
 m <- sapply(c('m1','m2','m3'), function(x) rowMeans(a[,which(meas==x),drop=FALSE]))
 for (pair in list(c('m1','m2'),c('m1','m3'),c('m2','m3'))) {
   d <- m[,pair[1]]-m[,pair[2]]; q <- quantile(d,c(.025,.5,.975))
   rows[[length(rows)+1]] <- data.table(tag=lab, contrast=paste(pair,collapse='-'), mean=mean(d), median=q[2], l95=q[1], u95=q[3], p_pos=mean(d>0), p_neg=mean(d<0))
 }
}
S <- rbindlist(rows); fwrite(S,file.path(work,'results','overlap_m123_pairwise.csv'))
print(S[,.(contrast, mean=round(100*mean,2), l95=round(100*l95,2), u95=round(100*u95,2), p_pos=round(p_pos,3), sign=ifelse(p_pos>.5,'+','-')), by=.(tag)][order(contrast,tag)])
cat('\nmeans across tags:\n'); print(S[,.(mean_pp=round(100*mean(mean),2), min_pp=round(100*min(mean),2), max_pp=round(100*max(mean),2), n_pos=sum(mean>0), n=.N),by=contrast])
