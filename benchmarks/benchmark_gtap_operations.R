# Run from the development root with a local GTAP v7 TABLO file. Each mode
# runs in a fresh process so Linux VmHWM describes just one configuration.
args = commandArgs(TRUE)
stopifnot(length(args) == 4L, file.exists(Sys.getenv("GEMODELR_GTAP_V7_TAB")))
regions = as.integer(args[1])
goods = as.integer(args[2])
mode = args[3]
directory = args[4]
stopifnot(dir.exists(directory), file.exists("/proc/self/status"),
          grepl("^(lu[0-3]|structured|cached|uncached)(-swap)?$", mode))
if (regions > 3 && startsWith(mode, "lu0")) {
  stop("Natural ordering can exhaust memory on the larger fixtures")
}
pkgload::load_all(quiet = TRUE)
source("tests/testthat/helper-gtap.R")
m = GEModel$new()
m$loadTablo(Sys.getenv("GEMODELR_GTAP_V7_TAB"))
m$gtap()$setStandardClosure()
m$loadData(gtapFixture(regions, goods), "sparse")
if (grepl("-swap", mode)) m$swapClosure("ams[chm,chn,pol]", "qxs[chm,chn,pol]")
m$setShocks(m$gtap()$tariffShock("chm", "chn", "pol", 5))
s = m$sparseState
idx = sparse_select_simulation_index(m$sparseIndex, m$sparseSpec, s, FALSE)
idx$column_order = sparse_lhs_column_order(idx, s)
shocks = sparse_resolve_shocks(m, s, idx)
options(GEModelR.sparse.cache_positions = startsWith(mode, "cached"))
emit = function() sparse_emit_system(s, idx, shocks)
e = emit()
A = e$A
b = e$rhs
identity = list(
  system = .serialization_body_fingerprint(
    list(A@Dim, A@i, A@p, A@x, b, idx$column_order, idx$swaps)
  ),
  inputs = unname(tools::md5sum(c(Sys.getenv("GEMODELR_GTAP_V7_TAB"),
                                 "tests/testthat/helper-gtap.R"))),
  implementation = tools::md5sum(c(list.files("R", full.names = TRUE),
                                    list.files("src", "[.](cpp|h)$", full.names = TRUE))),
  R = R.version.string, Matrix = as.character(packageVersion("Matrix")),
  threads = Sys.getenv(c("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS"))
)
if (startsWith(mode, "lu")) {
  options(GEModelR.sparse.lu_order = as.integer(substr(mode, 3, 3)))
  run = function() solve_sparse_system(A, b)
} else if (startsWith(mode, "structured")) {
  part = sparse_gtap_elimination_partition(idx, s)
  run = function() sparse_exact_structured_solve(A, b, part)$solution
} else {
  run = function() {
    trial = emit()
    stopifnot(identical(trial$A, A), identical(trial$rhs, b))
    trial$A@x
  }
}
x = run()
times = vapply(1:3, function(i) {
  gc()
  t = system.time(y <- run(), gcFirst = FALSE)[3]
  stopifnot(identical(x, y))
  unname(t)
}, numeric(1))
residual = if (startsWith(mode, "lu") || startsWith(mode, "structured")) {
  sparse_true_residual(A, x, b)$relative_l2
} else 0
peak = grep("^VmHWM", readLines("/proc/self/status"), value = TRUE)
rss = as.numeric(gsub("[^0-9]", "", peak))
summary = data.frame(regions, goods, mode, n = nrow(A), nnz = length(A@x),
                     seconds = median(times), rssKiB = rss, residual)
print(summary)
saveRDS(list(summary = summary, times = times, solution = x, identity = identity),
        file.path(directory, paste(regions, goods, mode, "rds", sep = ".")))
