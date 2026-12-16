# Compare like-for-like runs from benchmark_gtap_operations.R.
args = commandArgs(TRUE)
stopifnot(length(args) == 1L)
compare = function(n, g, baseline, candidate) {
  read = function(mode) readRDS(file.path(args[1], paste(n, g, mode, "rds", sep = ".")))
  a = read(baseline)
  b = read(candidate)
  stopifnot(length(a$identity) > 0, identical(a$identity, b$identity),
            identical(a$summary[c("regions", "goods", "n", "nnz")],
                      b$summary[c("regions", "goods", "n", "nnz")]),
            length(a$solution) == length(b$solution))
  ratio = b$summary$seconds / a$summary$seconds
  rss = b$summary$rssKiB / a$summary$rssKiB
  difference = max(abs(a$solution - b$solution))
  residual = max(a$summary$residual, b$summary$residual)
  if (candidate == "cached") stopifnot(identical(a$solution, b$solution))
  data.frame(n, g, baseline, candidate, ratio, rss, difference, residual,
             passed = isTRUE(ratio <= 0.8 && rss <= 1.1 &&
                             difference <= 1e-6 && residual <= 2e-7))
}
checks = do.call(rbind, lapply(list(c(16, 6), c(23, 4)), function(shape) {
  rbind(compare(shape[1], shape[2], "lu3", "lu2"),
        compare(shape[1], shape[2], "uncached", "cached"))
}))
print(checks)
swap = compare(23, 4, "lu1-swap", "structured-swap")
print(swap)
stopifnot(swap$difference <= 1e-6, swap$residual <= 2e-7)
if (!all(checks$passed[checks$candidate == "lu2"])) quit(status = 1L)
