# Compare like-for-like runs from benchmark_gtap_operations.R.
args = commandArgs(TRUE)
stopifnot(length(args) %in% 1:2)
gate = if (length(args) == 2L) args[2] else "lu2"
stopifnot(gate %in% c("all", "lu2", "cached", "structured-swap"))
compare = function(n, g, baseline, candidate) {
  read = function(mode) {
    path = file.path(args[1], paste(n, g, mode, "rds", sep = "."))
    run = readRDS(path)
    s = run$summary
    ids = run$identity
    hashes = c(ids$system, ids$inputs, ids$implementation)
    stopifnot(is.data.frame(s), nrow(s) == 1L, identical(s$mode, mode),
              isTRUE(s$regions == n), isTRUE(s$goods == g),
              isTRUE(s$n > 0), isTRUE(s$nnz > 0),
              is.numeric(run$times), length(run$times) == 3L,
              all(is.finite(run$times)), all(run$times > 0),
              identical(unname(s$seconds), unname(median(run$times))),
              isTRUE(is.finite(s$rssKiB) & s$rssKiB > 0),
              isTRUE(is.finite(s$residual) & s$residual >= 0),
              is.numeric(run$solution), all(is.finite(run$solution)),
              length(ids$system) == 1L, length(ids$inputs) == 2L,
              length(ids$implementation) > 0L,
              all(grepl("^[0-9a-f]{32}$", hashes)),
              length(ids$R) == 1L, length(ids$Matrix) == 1L,
              identical(names(ids$threads), c("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS")))
    size = if (mode %in% c("cached", "uncached")) s$nnz else s$n
    stopifnot(isTRUE(length(run$solution) == size))
    run
  }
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
checks = do.call(rbind, lapply(list(c(16, 6), c(19, 5), c(23, 4)), function(shape) {
  rbind(compare(shape[1], shape[2], "lu3", "lu2"),
        compare(shape[1], shape[2], "uncached", "cached"))
}))
print(checks)
swap = compare(23, 4, "lu1-swap", "structured-swap")
print(swap)
checks = rbind(checks, swap)
# A correctness failure in any operation invalidates the run.
stopifnot(all(is.finite(checks$difference)), all(checks$difference <= 1e-6),
          all(checks$residual <= 2e-7))
selected = gate == "all" | checks$candidate == gate
cat("Performance gate", gate, "covers", sum(selected), "comparisons\n")
if (!any(selected) || !all(checks$passed[selected])) quit(status = 1L)
