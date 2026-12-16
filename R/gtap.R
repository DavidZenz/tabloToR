# Optional GTAP v7 operations. Resolve data at call time so the same helper
# object works after a successful solve, data reload or checkpoint restore.
.gtap_data = function(model, required) {
  .gemodelr_require_runtime(model, "gtap")
  data = if (identical(model$loadedEngine, "sparse")) {
    sparse_state_data(model$sparseState)
  } else model$data
  missing = setdiff(required, names(data))
  if (length(missing)) stop("GTAP v7 fields unavailable: ",
                            paste(missing, collapse = ", "), call. = FALSE)
  for (name in required) {
    value = data[[name]]
    if (!is.numeric(value) || any(!is.finite(value))) {
      stop("Expected finite GTAP values for ", name, call. = FALSE)
    }
  }
  data
}

.gtap_standard_variables = function() {
  # GTAP v7 technology, endowments, policy instruments, slack variables
  # and world factor-price numeraire.
  c(
    "pfactwld", "pop", "qe", "qesf", "dpgov", "dppriv", "dpsave", "au",
    "profitslack", "incomeslack", "psaveslack", "cgdslack", "endwslack",
    "tradslack", "tm", "tms", "tx", "txs", "to", "tinc", "tfd", "tfm",
    "tfe", "tgd", "tgm", "tid", "tim", "tpdall", "tpmall", "tpreg",
    "ams", "atall", "atd", "atf", "atm", "ats",
    paste0("af", c("all", "com", "reg", "sec")),
    paste0("afe", c("all", "com", "reg", "sec")),
    paste0("aint", c("all", "reg", "sec")),
    paste0("ao", c("all", "reg", "sec")),
    paste0("ava", c("all", "reg", "sec"))
  )
}

.gtap_tariff = function(model, commodity, source, destination, points) {
  data = .gtap_data(model, c("vcif", "vmsb"))
  axes = dimnames(data$vcif)
  if (length(axes) != 3L || any(lengths(axes) == 0L) ||
      !identical(axes, dimnames(data$vmsb)) ||
      !identical(axes, dimnames(data$tms))) {
    stop("Expected matching GTAP commodity, source and destination axes",
         call. = FALSE)
  }
  selectors = list(commodity, source, destination)
  ids = lapply(seq_along(axes), function(i) {
    selector = selectors[[i]]
    id = match(tolower(selector), tolower(axes[[i]]))
    if (!is.character(selector) || !length(id) || anyNA(id) ||
        anyDuplicated(id)) stop("Invalid or repeated GTAP tariff coordinate",
                                call. = FALSE)
    id
  })
  grid = expand.grid(ids, KEEP.OUT.ATTRS = FALSE)
  positions = as.matrix(grid)
  cost = data$vcif[positions]
  paid = data$vmsb[positions]
  if (any(cost <= 0 | paid <= 0)) {
    stop("Tariff changes require strictly positive trade flows", call. = FALSE)
  }
  # The shock is a percentage change in the power of the tariff.
  power = paid / cost
  target = rep(1, length(cost))
  if (!is.null(points)) {
    if (!is.numeric(points) || length(points) != 1L || !is.finite(points)) {
      stop("percentagePoints must be a finite number", call. = FALSE)
    }
    target = power + points / 100
  }
  if (any(!is.finite(power) | power <= 0 | !is.finite(target) | target <= 0 |
          !is.finite(100 * (target / power - 1)))) {
    stop("Invalid tariff power", call. = FALSE)
  }
  labels = sprintf('tms["%s","%s","%s"]', axes[[1]][grid[[1]]],
                   axes[[2]][grid[[2]]], axes[[3]][grid[[3]]])
  setNames(100 * (target / power - 1), labels)
}

.gtap_database = function(model) {
  result = model$sourceData$loaded_data
  if (!is.list(result$gtapdata)) stop("Missing gtapdata input", call. = FALSE)
  data = .gtap_data(model, c("vcif", "vmsb"))
  # Use actual READ declarations, including aliased headers. Reverse any
  # reordering performed at load and retain the original HAR attributes.
  updated = .tablo_updated_coefficients(model$sparseSpec)
  for (statement in model$tabloStatements) {
    if (statement$class != "read" || isTRUE(statement$postsim)) next
    read = .parse_header_read(statement)
    if (!identical(read$file, "gtapdata") || !read$target %in% updated) next
    if (length(read$indices)) stop("Cannot export sliced GTAP READ", call. = FALSE)
    original = result$gtapdata[[read$header]]
    if (is.null(original) && read$optional) next
    current = data[[read$target]]
    if (is.null(original) || !is.numeric(current) || any(!is.finite(current))) {
      stop("Missing or invalid GTAP coefficient ", read$target, call. = FALSE)
    }
    # READ accepts flat input in storage order. Only named vectors read
    # into a single axis participate in label matching.
    target = original
    if (is.null(dim(target))) {
      if (length(dim(current)) == 1L && !is.null(names(target))) {
        target = array(target, length(target), list(names(target)))
      } else {
        current = as.vector(current)
      }
    }
    aligned = .tablo_header_values(target, current, read$target, read$file, read$header)
    original[] = as.vector(aligned)
    result$gtapdata[[read$header]] = original
  }
  result
}

.gtap_helpers = function(model) {
  force(model)
  list(
    setStandardClosure = function() model$setClosure(.gtap_standard_variables()),
    tariffShock = function(commodity, source, destination, percentagePoints) {
      if (is.null(percentagePoints)) stop("Supply percentagePoints or use removeTariff()")
      .gtap_tariff(model, commodity, source, destination, percentagePoints)
    },
    removeTariff = function(commodity, source, destination) {
      .gtap_tariff(model, commodity, source, destination, NULL)
    },
    collectResults = function() {
      fields = c("ev", "qgdp", "qo", "qxs", "walraslack")
      .gtap_data(model, fields)[fields]
    },
    updatedDatabase = function() .gtap_database(model),
    checkBalance = function(atol = 1e-6, rtol = 1e-6) {
      .gtap_balance(model, atol, rtol)
    }
  )
}
