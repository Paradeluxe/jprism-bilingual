suppressMessages({library(brms); library(posterior)})
outdir <- Sys.getenv('ILR_OUT')
tags <- c('gemma4-e2b','gemma4-e4b','gemma4-12b','qwen3-0.6b','qwen3-4b','qwen3-8b','qwen3-14b','qwen3.5-0.8b','qwen3.5-2b','qwen3.5-9b','qwen3.6-27b','qwen3.8-27b','arete-27b')
BANDS <- c('en','zh','ru','other','non')
LENS <- c('en','zh','ru'); PROMPT <- c('en','zh','ru'); ITYPE <- c('P1','P3','P4')
Vb <- matrix(c(sqrt(4/5), -sqrt(4/5)/4, -sqrt(4/5)/4, -sqrt(4/5)/4, -sqrt(4/5)/4,
               0, sqrt(3/4), -sqrt(3/4)/3, -sqrt(3/4)/3, -sqrt(3/4)/3,
               0, 0, sqrt(2/3), -sqrt(2/3)/2, -sqrt(2/3)/2,
               0, 0, 0, sqrt(1/2), -sqrt(1/2)), nrow=5, ncol=4, byrow=FALSE)
grid <- expand.grid(lens_lang=factor(LENS,levels=LENS), prompt_lang=factor(PROMPT,levels=PROMPT), item_type=factor(ITYPE,levels=ITYPE))
rows <- list()
for (tg in tags) {
  m <- readRDS(file.path(outdir,paste0('mvb_fit_',tg,'.rds')))
  ep <- posterior_epred(m,newdata=grid,re_formula=NA)
  stopifnot(length(dim(ep))==3, dim(ep)[2]==nrow(grid), dim(ep)[3]==4)
  for (scope in c('balanced',LENS)) {
    idx <- if (scope=='balanced') seq_len(nrow(grid)) else which(grid$lens_lang==scope)
    comp <- matrix(NA_real_, nrow=nrow(ep), ncol=5)
    for (d in seq_len(nrow(ep))) {
      zm <- sapply(1:4, function(j) mean(ep[d,idx,j]))
      clr <- as.vector(zm %*% t(Vb))
      p <- exp(clr); comp[d,] <- 100*p/sum(p)
    }
    for (j in 1:5) {
      q <- quantile(comp[,j],c(.025,.5,.975))
      rows[[length(rows)+1]] <- data.frame(tag=tg,scope=scope,band=BANDS[j],mean=mean(comp[,j]),median=q[2],l95=q[1],u95=q[3])
    }
  }
  cat('done',tg,'\n',flush=TRUE)
}
write.csv(do.call(rbind,rows),file.path(outdir,'composition_aitchison_f32.csv'),row.names=FALSE)
