# Run from the development root with the package under test installed.
# GEMODELR_GTAP_V7_TAB points at a local TABLO file. All flows are synthetic.
library(GEModelR)
source("tests/testthat/helper-gtap.R")
args = commandArgs(trailingOnly = TRUE)
threads = if (length(args)) as.integer(args[1L]) else 1L
path = Sys.getenv("GEMODELR_GTAP_V7_TAB")
stopifnot(length(args) <= 1L, !is.na(threads), threads >= 1L, file.exists(path))
cat("Package", find.package("GEModelR"), "\nModel MD5", unname(tools::md5sum(path)),
    "\nRequested C++ threads", threads, "\n")
# Uneven panels and batches exercise partial global blocks and final batches.
options(GEModelR.sparse.schur_cpp_threads = threads,
        GEModelR.sparse.schur_region_batch_size = 3L,
        GEModelR.sparse.schur_panel_size = 17L)
model = GEModel$new()
model$loadTablo(path)
g = model$gtap()
g$setStandardClosure()
incoming = c("ams[chm,chn,pol]", "tfm[chm,food,pol]", "qe[capital,pol]")
outgoing = c("qxs[chm,chn,pol]", "pfm[chm,food,pol]", "rorc[pol]")
cases = list(
  standard = NULL,
  quota = list("tms[chm,chn,pol]", "qxs[chm,chn,pol]"),
  cross = list("ams[chm,chn,pol]", "qxs[food,pol,row]"),
  trade = list("ams[chm,chn,pol]", "qxs[chm,pol,chn]"),
  sector = list("tfm[chm,food,pol]", "pfm[food,chm,pol]"),
  mixed = list(incoming, outgoing),
  reversed = list(incoming, outgoing[c(3, 1, 2)]),
  regional = list("qe[capital,pol]", "rorc[chn]"),
  paired = list(c("ams[chm,chn,pol]", "ams[food,pol,row]"),
                c("qxs[food,pol,row]", "qxs[chm,chn,pol]"))
)
backends = c("Matrix", "StructuredSchur", "StructuredSchurFGMRES",
             "StructuredSchurFGMRESCpp")
sizes = c(3L, 6L, 9L)
count = 0L
worst = 0
for (n in sizes) {
  db = gtapShipment(scale = 0.1, nRegions = n)
  for (case in names(cases)) {
    steps = if (n == 3L && case %in% c("quota", "mixed", "reversed", "standard")) {
      c(1L, 2L)
    } else 1L
    for (backend in backends) {
      cat(n, case, backend, " ")
      options(GEModelR.sparse.cache_positions = backend != "Matrix")
      model$loadData(db, engine = "sparse")
      model$setShocks(NULL)
      if (!is.null(cases[[case]])) do.call(model$swapClosure, cases[[case]])
      model$setShocks(if (case == "quota") {
        c("qxs[chm,chn,pol]" = -1)
      } else g$tariffShock(c("chm", "food"), "chn", "pol", 0.15))
      model$solveModel(iter = 1, steps = steps, engine = "sparse", backend = backend,
                       postsim = FALSE, diagnostics = TRUE)
      x = model$solution
      slack = g$collectResults()$walraslack
      residual = model$lastDiagnostics$max_full_relative_residual
      stopifnot(length(x) > 0L, length(names(x)) == length(x),
                !anyDuplicated(names(x)), all(is.finite(x)),
                length(slack) == 1L, abs(slack) < 1e-7,
                length(residual) == 1L, is.finite(residual), residual <= 2e-7)
      if (backend == "Matrix") {
        reference = x
        if (case == "mixed") mixed = x
        if (case == "reversed") {
          stopifnot(setequal(names(x), names(mixed)),
                    max(abs(x - mixed[names(x)])) < 1e-6)
        }
      }
      stopifnot(identical(names(x), names(reference)))
      difference = max(abs(x - reference))
      stopifnot(difference < 1e-6)
      worst = max(worst, difference)
      count = count + 1L
      cat("n", length(x), "diff", difference, "residual", residual,
          "walraslack", slack, "PASS\n")
    }
  }
}
stopifnot(count == length(sizes) * length(cases) * length(backends))
cat("Passed", count, "solves. Maximum absolute difference", worst, "\n")
