# Child process of compare_builds.py. Use trusted local fixtures only.
args = commandArgs(TRUE)
if (args[1] == "compare") {
  a = readRDS(args[2])
  b = readRDS(args[3])
  stopifnot(identical(a$inputs, b$inputs), identical(a$index, b$index),
            identical(names(a), names(b)))
  compare = function(a, b) {
    if (identical(a, b)) return(0)
    stopifnot(identical(attributes(a), attributes(b)), length(a) == length(b))
    if (is.list(a)) return(max(0, vapply(seq_along(a), function(i) {
      compare(a[[i]], b[[i]])
    }, numeric(1))))
    stopifnot(is.numeric(a), is.numeric(b), identical(is.na(a), is.na(b)),
              identical(is.nan(a), is.nan(b)))
    max(0, abs(a[!is.na(a)] - b[!is.na(b)]))
  }
  gap = compare(a, b)
  stopifnot(is.finite(gap), gap <= 1e-6)
  cat(gap)
  quit(save = "no")
}
stopifnot(length(args) == 5L, args[1] == "run")
lib = normalizePath(args[2], mustWork = TRUE)
library(GEModelR, lib.loc = lib)
stopifnot(identical(normalizePath(find.package("GEModelR")), file.path(lib, "GEModelR")))
library(Matrix)
case = readRDS(args[3])
tab = normalizePath(args[4], mustWork = TRUE)
out = args[5]
stopifnot(is.list(case), is.list(case$data), is.numeric(case$shocks),
          is.character(case$closure), length(case$backend) == 1L)
regions = Sys.getenv("GE_COMPARE_REGIONS")
if (nzchar(regions) && isTRUE(case$gtap)) {
  stopifnot(length(case$data$gtapsets$reg) == as.integer(regions))
}
profile = identical(Sys.getenv("GE_COMPARE_PROFILE"), "1")
inputs = c(unname(tools::md5sum(c(args[3], tab))), as.character(getRversion()),
           as.character(packageVersion("Matrix")), case$backend)
options(GEModelR.sparse.cache_positions = FALSE, GEModelR.sparse.lu_order = NULL)
start = proc.time()
m = GEModel$new()
m$loadTablo(tab)
m$setClosure(case$closure)
m$setMemoryBudget(32 * 1024^3)
m$loadData(case$data, engine = "sparse")
if (length(case$swaps)) m$swapClosure(case$swaps[[1]], case$swaps[[2]])
m$setShocks(case$shocks)
gcInfo = gc.time(TRUE)
if (profile) Rprof(paste0(out, ".prof"), interval = .01, gc.profiling = TRUE)
t = proc.time()
suppressMessages(m$solveModel(iter = 1L, steps = 1L, engine = "sparse",
  backend = case$backend, diagnostics = TRUE, postsim = FALSE,
  output = "compact", variables = case$variables))
end = proc.time()
if (profile) {
  Rprof(NULL)
  samples = summaryRprof(paste0(out, ".prof"))$by.total
  write.csv(data.frame(name = gsub('"', '', rownames(samples)), samples),
            paste0(out, "-profile.csv"), row.names = FALSE)
}
gcElapsed = gc.time()[3] - gcInfo[3]
peak = grep("^VmHWM:", readLines("/proc/self/status"), value = TRUE)
d = m$lastDiagnostics
residual = d$max_full_relative_residual
stopifnot(length(m$solution) == m$sparseIndex$equation_count,
          all(is.finite(m$solution)), length(residual) == 1L,
          is.finite(residual), residual <= 2e-7, d$accepted_numerical_state)
index = lapply(m$sparseIndex$variables, function(v) {
  list(v$name, v$sets, v$lengths, v$exogenous, v$endo_start, v$exceptions, v$replacement)
})
headers = if (isTRUE(case$gtap)) m$gtap()$updatedDatabase()$gtapdata else NULL
saveRDS(list(inputs = inputs, index = index, solution = m$solution,
             fields = m$compactOutput, headers = headers),
        paste0(out, ".rds"), compress = FALSE)
write.csv(data.frame(inputs = paste(inputs, collapse = "/"),
  equations = length(m$solution), solve = end[3] - t[3], total = end[3] - start[3],
  cpu = sum((end - t)[1:2]), peak = as.numeric(gsub("[^0-9]", "", peak)) / 1024,
  matrix = d$phase_seconds$matrix_seconds, linear = d$phase_seconds$factor_solve_seconds,
  update = d$phase_seconds$update_seconds, gc = gcElapsed, residual = residual),
  paste0(out, ".csv"), row.names = FALSE)
