# Private workflow for local GTAP v7 inputs. Use an installed development
# build and run with the model path, database directory and memory budget
# (GiB). The fourth argument optionally selects a supported sparse backend.
args = commandArgs(TRUE)
stopifnot(length(args) %in% 3:4, file.exists(args[1]), dir.exists(args[2]))
budget = as.numeric(args[3]) * 1024^3
stopifnot(is.finite(budget), budget > 0)
backend = if (length(args) == 4L) args[4] else "StructuredSchurFGMRES"
stopifnot(backend %in% c("Matrix", "StructuredSchur", "StructuredSchurFGMRES"))
paths = c(gtapsets = "sets.har", gtapdata = "basedata.har", gtapparm = "default.prm")
db = lapply(paths, function(file) HARr::read_har(file.path(args[2], file)))
model = GEModelR::GEModel$new()
model$loadTablo(args[1])
g = model$gtap()
g$setStandardClosure()
model$loadData(db, engine = "sparse")
model$setMemoryBudget(budget)
baseline = g$checkBalance()
print(baseline)
if (any(!baseline$passed)) warning("Inspect input balance discrepancies before interpreting scenarios")
plan = model$estimateMemory("sparse", postsim = FALSE, backend = backend)
print(c(endogenous = plan$endogenous_positions,
        peakGiB = plan$estimated_peak_bytes / 1024^3, budgetGiB = budget / 1024^3))
if (plan$estimated_peak_bytes > budget) {
  stop("The selected backend exceeds the configured budget before assembly")
}
run = function(shocks) {
  model$setShocks(shocks)
  model$solveModel(iter = 1, steps = 1, engine = "sparse", backend = backend,
                   output = "compact", variables = c("ev", "qgdp", "pds", "walraslack"),
                   diagnostics = TRUE, postsim = FALSE)
  result = g$collectResults()
  print(c(maxGDP = max(abs(result$qgdp)), walraslack = result$walraslack))
  print(g$checkBalance())
  invisible(result)
}
zero = run(NULL)
stopifnot(all(vapply(zero, function(x) max(abs(x)) < 1e-6, logical(1))))
model$loadData(db, "sparse")
numeraire = run(c("pfactwld[]" = 10))
stopifnot(max(abs(numeraire$qgdp)) < 1e-5,
          max(abs(model$compactOutput$pds - 10)) < 1e-5)
if (any(!baseline$passed)) stop("Input database does not meet the accounting tolerance")
