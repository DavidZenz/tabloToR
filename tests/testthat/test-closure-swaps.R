test_that("both engines support partial closures and restore swapped state", {
  for (engine in c("sparse", "legacy")) {
    m = make_three_region_model(engine)
    m$swapClosure('tax["south"]', 'q["south"]')
    m$setShocks(c('tax["north"]' = 4, 'q["south"]' = 3))
    solve_three_region_once(m, engine)
    expect_equal(unname(as.numeric(m$solution['tax["south"]'])), 2, tolerance = 1e-10)
    expect_equal(unname(as.numeric(m$solution['q["north"]'])), 4, tolerance = 1e-10)
    path = tempfile(fileext = ".rds")
    m$saveState(path)
    expect_identical(readRDS(path)$schema_version, 2L)
    restored = GEModel$new()
    restored$loadState(path)
    expect_equal(restored$solution, m$solution)
    restored$setShocks(c('q["south"]' = 6))
    solve_three_region_once(restored, engine)
    expect_equal(as.numeric(restored$solution['tax["south"]']), 4, tolerance = 1e-10)
    restored$setClosure("tax")
    expect_length(restored$.closureSwaps, 0)
    expect_length(restored$explicitShocks$labels, 0)
  }
})

test_that("closure changes validate the entire batch before mutation", {
  for (engine in c("sparse", "legacy")) {
    m = make_three_region_model(engine)
    m$setShocks(c('tax["north"]' = 1))
    expect_error(m$setClosure('q["east"]'), "swapClosure")
    expect_error(m$swapClosure(c("tax[south]", "tax[north]"),
                               c("q[south]", "q[north]")), "nonzero")
    expect_error(m$swapClosure("tax[south]", "q[west]"), "resolve")
    expect_error(m$swapClosure("q[south]", "tax[south]"), "currently")
    expect_error(m$swapClosure("tax[north]", "tax[north]"), "Duplicate")
    expect_length(m$.closureSwaps, 0)
    m$setShocks(NULL)
    m$swapClosure(c("tax[south]", "tax[north]"), c("q[south]", "q[north]"))
    m$swapClosure("q[south]", "tax[south]")
    expect_identical(m$.closureSwaps$endo, 'tax["north"]')
    m$swapClosure("q[north]", "tax[north]")
    expect_length(m$.closureSwaps, 0)
  }
})

test_that("scalar assembly and vectorization agree under partial closure", {
  run = function(vectorized) {
    withr::local_options(list(GEModelR.sparse.vectorized = vectorized))
    m = make_three_region_model()
    m$swapClosure("tax[2]", "q[2]")
    m$setShocks(c('q["south"]' = 3, 'tax["east"]' = 5))
    m$solveModel(iter = 2, steps = c(1, 2), engine = "sparse", postsim = TRUE)
    expect_equal(as.numeric(m$data$q[1:2]), c(0, 3), tolerance = 1e-10)
    expect_gt(m$data$q[3], 9)
    path = tempfile()
    m$saveState(path)
    payload = readRDS(path)
    payload$swaps$exo = "q[bad]"
    saveRDS(payload, path)
    before = m$solution
    expect_error(m$loadState(path), "resolve")
    expect_identical(before, m$solution)
    m$solution
  }
  expect_equal(run(TRUE), run(FALSE))
})

test_that("a reload drops only shocks on retired swapped coordinates", {
  for (engine in c("sparse", "legacy")) {
    m = make_three_region_model(engine)
    m$swapClosure("tax[south]", "q[south]")
    m$setShocks(c('tax["north"]' = 2, 'q["south"]' = 3))
    m$loadData(three_region_input_data(), engine)
    expect_length(m$.closureSwaps, 0)
    expect_identical(m$explicitShocks$labels, 'tax["north"]')
    solve_three_region_once(m, engine)
    expect_equal(as.numeric(m$solution), c(2, 0, 0))
  }
})
