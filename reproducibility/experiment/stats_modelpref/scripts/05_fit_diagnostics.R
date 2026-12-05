# Diagnostics for the Arete fit: which parameters are under-mixed?
suppressMessages({library(brms); library(posterior)})
m <- readRDS('experiment/stats_modelpref/results/mv_fit_arete-27b.rds')
r <- brms::rhat(m)
r <- r[!is.na(r)]
r <- sort(r, decreasing = TRUE)
cat('top 15 Rhat parameters:\n')
print(round(head(r, 15), 4))
cat('\nparameters with Rhat > 1.01:', sum(r > 1.01), 'of', length(r), '\n')
cat('fixed-effect parameters with Rhat > 1.01:',
    sum(grepl('^b_', names(r)) & r > 1.01), '\n')
cat('probe-correlation parameters with Rhat > 1.01:',
    sum(grepl('^cor_', names(r)) & r > 1.01), '\n')
cat('sd parameters with Rhat > 1.01:', sum(grepl('^sd_', names(r)) & r > 1.01), '\n')
cat('sigma/rescor parameters with Rhat > 1.01:',
    sum(grepl('^(sigma|rescor)', names(r)) & r > 1.01), '\n')
nr <- brms::neff_ratio(m)
nr <- nr[!is.na(nr)]
cat('\nmin ESS ratio overall:', round(min(nr), 4), ' parameter:',
    names(which.min(nr)), '\n')
cat('min ESS ratio among fixed effects:', round(min(nr[grepl('^b_', names(nr))]), 4), '\n')
sf <- summary(m)$fixed
cat('fixed-effect Rhat range:', round(range(sf$Rhat, na.rm = TRUE), 4),
    ' bulk ESS range:', round(range(sf$Bulk_ESS, na.rm = TRUE)), '\n')
