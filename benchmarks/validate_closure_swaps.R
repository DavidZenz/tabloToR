# Run from the development root. No GTAP files or other inputs are needed.
# This intentionally uses an independent dense system rather than the
# compiler's matrix or either solver's output as the expected answer.
pkgload::load_all(quiet = TRUE)
args = commandArgs(TRUE)
trials = if (length(args)) as.integer(args[1L]) else 120L
stopifnot(length(args) <= 1L, is.finite(trials), trials > 0L)
set.seed(20261216)

# The nine outputs x, y, z are a linear map of nine inputs a, b, p.
# Split the map into nine READ headers to exercise repeated axes, sums,
# scalar references, and the ordering of TABLO and R dimensions.
tablo = c(
  "Set good (aa,bb,cc);", "Set reg (east,west);",
  "Coefficient (all,i,good)(all,r,reg)(all,j,good)(all,s,reg) weights(i,r,j,s);",
  'Read weights from file base header "WGHT";',
  "Coefficient (all,i,good)(all,r,reg)(all,s,reg) links(i,r,s);",
  'Read links from file base header "LINK";',
  "Coefficient (all,i,good)(all,r,reg) costs(i,r);",
  'Read costs from file base header "COST";',
  "Coefficient (all,r,reg)(all,i,good)(all,s,reg) shares(r,i,s);",
  'Read shares from file base header "SHAR";',
  "Coefficient (all,r,reg)(all,s,reg) flows(r,s);",
  'Read flows from file base header "FLOW";',
  "Coefficient (all,r,reg) k(r);", 'Read k from file base header "K";',
  "Coefficient (all,i,good)(all,r,reg) demand(i,r);",
  'Read demand from file base header "DEMD";',
  "Coefficient (all,r,reg) v(r);", 'Read v from file base header "V";',
  "Coefficient net;", 'Read net from file base header "NET";',
  "Variable (change)(all,i,good)(all,r,reg) a(i,r);",
  "Variable (change)(all,r,reg) b(r);", "Variable (change) p;",
  "Variable (change)(all,i,good)(all,r,reg) x(i,r);",
  "Variable (change)(all,r,reg) y(r);", "Variable (change) z;",
  "Equation prod (all,i,good)(all,r,reg) x(i,r) = sum(j,good,sum(s,reg,weights(i,r,j,s)*a(j,s))) + sum(s,reg,links(i,r,s)*b(s))+costs(i,r)*p;",
  "Equation regional (all,r,reg) y(r) = sum(i,good,sum(s,reg,shares(r,i,s)*a(i,s)))+sum(s,reg,flows(r,s)*b(s))+k(r)*p;",
  "Equation world z = sum(i,good,sum(r,reg,demand(i,r)*a(i,r)))+sum(r,reg,v(r)*b(r))+net*p;"
)
path = tempfile(fileext = ".tab")
writeLines(tablo, path)
goods = c("aa", "bb", "cc")
regions = c("east", "west")
labels = function(a, b, p) {
  grid = outer(goods, regions, function(g, r) sprintf('%s["%s","%s"]', a, g, r))
  c(as.vector(grid), sprintf('%s["%s"]', b, regions), sprintf("%s[]", p))
}
allLabels = c(labels("a", "b", "p"), labels("x", "y", "z"))
W = matrix(rnorm(81), 9, 9)
inputs = list(base = list(
  wght = array(W[1:6, 1:6], c(3, 2, 3, 2)),
  link = array(W[1:6, 7:8], c(3, 2, 2)),
  cost = array(W[1:6, 9], c(3, 2)),
  shar = array(W[7:8, 1:6], c(2, 3, 2)),
  flow = W[7:8, 7:8], k = W[7:8, 9],
  demd = array(W[9, 1:6], c(3, 2)), v = W[9, 7:8], net = W[9, 9]
))
A = cbind(-W, diag(9))
models = lapply(c(scalar = "sparse", vector = "sparse", cached = "sparse",
                  legacy = "legacy"), function(engine) {
  model = GEModel$new()
  model$loadTablo(path)
  model$setClosure(c("a", "b", "p"))
  model$loadData(inputs, engine)
  model
})
direct = function(values) {
  grid = function(v) {
    array(v, c(3, 2), list(good = goods, reg = regions))[3:1, 2:1, drop = FALSE]
  }
  byRegion = function(v) rev(setNames(v, regions))
  v = unname(values)
  list(a = grid(v[1:6]), b = byRegion(v[7:8]), p = v[9],
       x = grid(v[10:15]), y = byRegion(v[16:17]), z = v[18])
}

fixed = setNames(seq_along(allLabels) <= 9L, allLabels)
worst = setNames(numeric(length(models)), names(models))
checkpoint = tempfile(fileext = ".rds")
for (step in seq_len(trials)) {
  count = sample.int(5L, 1L)
  incoming = sample(names(fixed)[fixed], count)
  outgoing = sample(names(fixed)[!fixed], count)
  fixed[incoming] = FALSE
  fixed[outgoing] = TRUE
  shock = setNames(rnorm(9), sample(names(fixed)[fixed]))
  shock[seq_len(sample.int(6L, 1L))] = 0
  shock = shock[shock != 0]
  source = setNames(numeric(18), allLabels)
  source[names(shock)] = shock
  expected = source
  expected[!fixed] = solve(A[, !fixed], -A[, fixed] %*% source[fixed])

  for (mode in names(models)) {
    model = models[[mode]]
    options(GEModelR.sparse.vectorized = mode != "scalar",
            GEModelR.sparse.cache_positions = mode == "cached")
    model$variableValues = list()
    model$setShocks(NULL)
    model$swapClosure(incoming, outgoing)
    if (step %% 5L == 0L) {
      model$variableValues = direct(source)
    } else model$setShocks(shock)
    suppressMessages(model$solveModel(
      iter = if (step %% 7L == 0L) 2L else 1L,
      steps = if (step %% 6L == 0L) c(1L, 2L) else 1L,
      engine = model$loadedEngine,
      reduction = if (step %% 3L == 0L) "off" else "auto"
    ))
    result = model$solution
    stopifnot(length(result) == 9L, setequal(names(result), allLabels[!fixed]))
    actual = unlist(lapply(c("a", "b", "p", "x", "y", "z"), function(field) {
      as.numeric(model$data[[field]])
    }))
    # An unshocked exogenous coordinate may still have missing storage.
    actual[is.na(actual) & fixed & expected == 0] = 0
    error = max(abs(actual - expected), abs(result - expected[names(result)]))
    if (!is.finite(error) || error > 1e-8 * max(1, abs(expected))) {
      stop(sprintf("Trial %d in %s, maximum error %g", step, mode, error))
    }
    worst[mode] = max(worst[mode], error)
    if (step %% 11L == 0L) {
      model$saveState(checkpoint)
      restored = GEModel$new()
      restored$loadState(checkpoint)
      stopifnot(identical(result, restored$solution),
                identical(model$.closureSwaps, restored$.closureSwaps))
      models[[mode]] = restored
    }
  }
}
cat("Passed", trials * length(models), "solves. Maximum absolute differences\n")
print(worst)
