#!/usr/bin/env Rscript

# Run each case in a fresh process so peak RSS is independent of earlier cases.
args = commandArgs(trailingOnly = TRUE)
arg = function(name, default = NULL) {
  value = args[startsWith(args, paste0(name, "="))]
  if (length(value)) sub(paste0(name, "="), "", value[[1L]], fixed = TRUE) else default
}
libraryPath = normalizePath(arg("--library"), mustWork = TRUE)
dependencyPath = arg("--dependencies")
.libPaths(c(libraryPath, dependencyPath, .libPaths()))
library(GEModelR)
library(Matrix)
outputDir = arg("--output-dir")
dir.create(outputDir, recursive = TRUE, showWarnings = FALSE)
repetitions = as.integer(arg("--repetitions", "5"))
case = arg("--case", "all")
threads = as.integer(arg("--threads", "1"))
stopifnot(repetitions >= 3L, threads >= 1L)
options(GEModelR.sparse.schur_cpp_threads = threads)
cases = c("public-small", "public-large", "public-small-diagnostics",
          "public-large-diagnostics", "lu-vector", "lu-panel", "lu-odd-panel",
          "lu-gtap-panel",
          "lu-large", "lu-wide", "schur-small", "schur-large")
if (case == "all") {
  script = normalizePath(sub("^--file=", "", grep(
    "^--file=", commandArgs(FALSE), value = TRUE
  )[[1L]]), mustWork = TRUE)
  for (name in cases) {
    child = c("--vanilla", script, paste0("--library=", libraryPath),
              if (!is.null(dependencyPath)) paste0("--dependencies=", dependencyPath),
              paste0("--output-dir=", outputDir),
              paste0("--repetitions=", repetitions), paste0("--threads=", threads),
              paste0("--case=", name))
    status = system2(file.path(R.home("bin"), "Rscript"), shQuote(child))
    if (status != 0L) stop(sprintf("Benchmark case %s failed", name))
  }
  files = file.path(outputDir, paste0(cases, "-t", threads, ".csv"))
  write.csv(do.call(rbind, lapply(files, read.csv)),
            file.path(outputDir, paste0("summary-t", threads, ".csv")), row.names = FALSE)
  quit(status = 0L)
}
if (!case %in% cases) stop("Unknown benchmark case")
set.seed(20261017)
native = function(name) getFromNamespace(name, "GEModelR")
peakRSS = function() {
  if (!file.exists("/proc/self/status")) return(NA_real_)
  value = grep("^VmHWM:", tryCatch(readLines("/proc/self/status"),
                                 error = function(error) character()), value = TRUE)
  if (!length(value)) return(NA_real_)
  as.numeric(sub("^VmHWM:[[:space:]]*([0-9]+).*", "\\1", value)) * 1024
}
setupStarted = proc.time()[[3L]]
cleanup = function() NULL
prepare = function() NULL
dimensions = ""
if (startsWith(case, "public")) {
  n = if (grepl("large", case, fixed = TRUE)) 1024L else 8L
  labels = paste0("r", seq_len(n))
  tablo = tempfile(fileext = ".tab")
  writeLines(c(
    sprintf("set reg (%s);", paste(labels, collapse = ",")),
    "variable (all,r,reg)(change) x(r);",
    "variable (all,r,reg) a(r);",
    "equation eq (all,r,reg) x(r) = a(r);"
  ), tablo)
  makeModel = function() {
    model = GEModel$new()
    model$loadTablo(tablo)
    model$setClosure("a")
    model$loadData(list(), engine = "sparse")
    model$setShocks(setNames(rep(1, n), paste0("a[", labels, "]")))
    model
  }
  preparedModel = makeModel()
  prepare = function() preparedModel
  fun = function(model) {
    model$solveModel(iter = 1, steps = 1, engine = "sparse", postsim = FALSE,
                     backend = "Matrix", output = "compact",
                     diagnostics = grepl("diagnostics", case, fixed = TRUE))
    model$solution
  }
  validate = function(value) max(abs(value - 1))
  dimensions = paste0("equations=", n)
} else if (startsWith(case, "lu")) {
  n = switch(case, "lu-vector" = 512L, "lu-panel" = 512L,
             "lu-odd-panel" = 513L, "lu-gtap-panel" = 2469L,
             "lu-large" = 2469L, "lu-wide" = 2048L)
  width = switch(case, "lu-vector" = 1L, "lu-panel" = 64L,
                 "lu-odd-panel" = 64L, "lu-gtap-panel" = 64L,
                 "lu-large" = 256L, "lu-wide" = 4096L)
  A = if (case == "lu-wide") {
    as(Diagonal(n, rep(4, n)), "generalMatrix")
  } else rsparsematrix(n, n, density = 0.02) + Diagonal(n, rep(n, n))
  factor = lu(A, order = 3L)
  rhs = matrix(rnorm(n * width), n, width)
  solveNative = native(".GEModelR_sparse_lu_solve")
  fun = function(unused) solveNative(factor, rhs)
  validate = function(value) {
    max(abs(value - as.matrix(solve(factor, rhs))))
  }
  dimensions = sprintf("n=%s;rhs=%s;factor_nnz=%s", n, width,
                        length(factor@L@x) + length(factor@U@x))
} else {
  large = case == "schur-large"
  localCount = if (large) 4L else 2L
  localSize = if (large) 512L else 64L
  regionCount = 8L
  regionSize = if (large) 128L else 16L
  globalSize = 4L
  externalSize = regionCount * regionSize + globalSize
  factors = lapply(seq_len(localCount), function(id) lu(
    rsparsematrix(localSize, localSize, density = 0.04) +
      Diagonal(localSize, rep(localSize, localSize)), order = 3L
  ))
  right = lapply(seq_len(localCount), function(id) rsparsematrix(
    localSize, externalSize, density = 0.04
  ))
  left = lapply(right, function(block) as(t(block), "CsparseMatrix"))
  direct = as(Diagonal(externalSize, rep(3, externalSize)), "generalMatrix")
  regions = lapply(seq_len(regionCount), function(id) {
    (id - 1L) * regionSize + seq_len(regionSize)
  })
  global = regionCount * regionSize + seq_len(globalSize)
  accumulate = native(".GEModelR_schur_accumulate_batch")
  fun = function(unused) accumulate(factors, left, right, direct, regions,
                                   as.integer(global), seq_len(regionCount),
                                   64L, threads)
  validate = function(value) {
    oracle = as.matrix(direct)
    for (id in seq_len(localCount)) {
      oracle = oracle - as.matrix(left[[id]] %*% solve(factors[[id]], right[[id]]))
    }
    max(vapply(seq_len(regionCount), function(id) max(
      abs(value$regional[[id]] - oracle[regions[[id]], regions[[id]], drop = FALSE]),
      abs(value$global_region[[id]] - oracle[global, regions[[id]], drop = FALSE])
    ), numeric(1)))
  }
  dimensions = sprintf("local=%sx%s;regions=%sx%s;global=%s;panel=64",
                        localCount, localSize, regionCount, regionSize, globalSize)
}
initialInput = prepare()
setupSeconds = proc.time()[[3L]] - setupStarted
setupPeakRSS = peakRSS()
warmups = if (startsWith(case, "public")) 3L else 1L
warmupStarted = proc.time()[[3L]]
for (warmup in seq_len(warmups)) invisible(fun(initialInput))
warmupSeconds = proc.time()[[3L]] - warmupStarted
initialInput = NULL
invisible(gc(verbose = FALSE))
times = numeric(repetitions)
calls = switch(case, "lu-vector" = 100L, "schur-small" = 50L,
               "public-small" = 10L, 1L)
answer = NULL
for (id in seq_len(repetitions)) {
  answer = NULL
  inputs = lapply(seq_len(calls), function(unused) prepare())
  gc(verbose = FALSE)
  started = proc.time()[[3L]]
  for (call in seq_len(calls)) answer = fun(inputs[[call]])
  times[[id]] = (proc.time()[[3L]] - started) / calls
}
measuredPeakRSS = peakRSS()
error = validate(answer)
if (!is.finite(error) || error > 1e-10) stop("Benchmark numerical comparison failed")
if (startsWith(case, "schur")) {
  write.csv(as.data.frame(answer$diagnostics),
            file.path(outputDir, paste0(case, "-t", threads, "-native.csv")),
            row.names = FALSE)
}
profile = file.path(outputDir, paste0(case, "-t", threads, "-Rprof.out"))
input = prepare()
profileSummary = NULL
if (isTRUE(capabilities("Rprof"))) {
  Rprof(profile, interval = 0.01)
  for (call in seq_len(calls)) invisible(fun(input))
  Rprof(NULL)
  profileSummary = tryCatch(summaryRprof(profile), error = function(error) NULL)
}
saveRDS(profileSummary, sub("out$", "rds", profile))
memoryProfile = file.path(outputDir, paste0(case, "-t", threads, "-Rprofmem.out"))
input = prepare()
allocatedBytes = NA_real_
if (isTRUE(capabilities("profmem"))) {
  Rprofmem(memoryProfile)
  invisible(fun(input))
  Rprofmem(NULL)
  allocations = suppressWarnings(as.numeric(sub(" .*", "", readLines(memoryProfile))))
  allocatedBytes = sum(allocations, na.rm = TRUE)
}
rConfig = function(name) paste(system2(file.path(R.home("bin"), "R"),
                                      c("CMD", "config", name), stdout = TRUE),
                               collapse = " ")
compiler = rConfig("CXX")
compilerCommand = strsplit(compiler, "[[:space:]]+")[[1L]][[1L]]
compilerVersion = tryCatch(system2(compilerCommand, "--version", stdout = TRUE)[[1L]],
                           error = function(error) NA_character_)
nativeFingerprint = unname(tools::md5sum(getLoadedDLLs()[["GEModelR"]][["path"]]))
makeconf = readLines(file.path(R.home("etc"), "Makeconf"), warn = FALSE)
openmpFlags = sub("^[^=]*=[[:space:]]*", "", grep(
  "^SHLIB_OPENMP_CXXFLAGS[[:space:]]*=", makeconf, value = TRUE
))
nativeCapabilities = native(".GEModelR_schur_cpp_capabilities")()
cpuInfo = if (file.exists("/proc/cpuinfo")) readLines("/proc/cpuinfo") else character()
cpuModel = sub("^[^:]+:[[:space:]]*", "", grep("^model name", cpuInfo, value = TRUE))
record = data.frame(
  case = case, dimensions = dimensions, seed = 20261017L, threads = threads,
  package = as.character(packageVersion("GEModelR")),
  r = R.version.string, matrix = as.character(packageVersion("Matrix")),
  rcpp = as.character(packageVersion("Rcpp")),
  compiler = compilerVersion, compiler_flags = rConfig("CXXFLAGS"),
  openmp_flags = paste(openmpFlags, collapse = " "),
  openmp_compiled = nativeCapabilities$openmp, native_md5_fingerprint = nativeFingerprint,
  cpu = if (length(cpuModel)) cpuModel[[1L]] else NA_character_,
  logical_cpus = parallel::detectCores(logical = TRUE),
  timestamp_utc = format(Sys.time(), tz = "UTC", usetz = TRUE),
  platform = R.version$platform, blas = unname(extSoftVersion()[["BLAS"]]),
  setup_seconds = setupSeconds, warmup_seconds = warmupSeconds,
  warmups = warmups, repetitions = repetitions,
  calls_per_repetition = calls,
  median_seconds = median(times), min_seconds = min(times), max_seconds = max(times),
  setup_peak_rss_bytes = setupPeakRSS, peak_rss_bytes = measuredPeakRSS,
  r_allocated_bytes = allocatedBytes, max_abs_difference = error
)
write.csv(record, file.path(outputDir, paste0(case, "-t", threads, ".csv")),
          row.names = FALSE)
write.csv(data.frame(repetition = seq_along(times), seconds = times),
          file.path(outputDir, paste0(case, "-t", threads, "-timings.csv")),
          row.names = FALSE)
print(record[c("case", "threads", "median_seconds", "peak_rss_bytes", "max_abs_difference")])
