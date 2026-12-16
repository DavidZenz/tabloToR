# Each incoming endogenous coordinate takes the column of its outgoing
# counterpart. This keeps the original block layout and avoids dense masks.
.closure_index = function(model) {
  if (length(model$sparseIndex)) return(model$sparseIndex)
  sparse_rebuild_columns(sparse_build_index(model$sparseSpec, model$data),
                         model$closure, model$.closureSwaps)
}

.closure_coordinates = function(labels, index) {
  refs = lapply(labels, sparse_parse_label, include_positions = TRUE)
  position = vapply(refs, sparse_global_for_ref, integer(1),
                    state = list(), bindings = list(), index = index)
  ids = vapply(refs, function(ref) index$variable_by_name[[ref$name]], integer(1))
  vars = index$variables[ids]
  local = position - vapply(vars, function(v) v$global_start, 0) + 1
  list(
    position = position, id = ids,
    label = vapply(seq_along(vars), function(i) {
      sparse_variable_label(vars[[i]], local[i], index)
    }, ""),
    exogenous = vapply(vars, function(v) isTRUE(v$exogenous), TRUE),
    column = as.integer(vapply(vars, function(v) v$endo_start, 0) + local - 1),
    change = vapply(vars, function(v) isTRUE(v$change), TRUE)
  )
}

.closure_compile = function(index, swaps) {
  index$swaps = NULL
  if (!length(swaps)) return(index)
  incoming = .closure_coordinates(swaps$endo, index)
  outgoing = .closure_coordinates(swaps$exo, index)
  if (!all(incoming$exogenous) || any(outgoing$exogenous) ||
      anyDuplicated(c(incoming$position, outgoing$position))) {
    stop("Invalid coordinate closure for the loaded model", call. = FALSE)
  }
  index$swaps = list(
    incoming = incoming$position, outgoing = outgoing$position,
    column = outgoing$column, change = incoming$change,
    labels = incoming$label, released = outgoing$label
  )
  for (id in unique(c(incoming$id, outgoing$id))) {
    v = index$variables[[id]]
    take = incoming$id == id
    v$exceptions = if (v$exogenous) incoming$position[take] else
      outgoing$position[outgoing$id == id]
    v$replacement = outgoing$column[take]
    index$variables[[id]] = v
  }
  index
}

.closure_columns = function(variable, positions) {
  if (variable$exogenous) {
    return(variable$replacement[match(positions, variable$exceptions)])
  }
  columns = as.integer(variable$endo_start + (positions - variable$global_start))
  columns[positions %in% variable$exceptions] = NA_integer_
  columns
}

.closure_is_exogenous = function(variable, positions) {
  xor(variable$exogenous, positions %in% variable$exceptions)
}

# Dropping overrides on a data reload or a new base closure must also
# remove shocks on the coordinates that become endogenous.
.closure_retire_shocks = function(model, exogenous_variables) {
  retired_variables = setdiff(c(model$closure,
    sub("\\[.*$", "", model$.closureSwaps$exo)), exogenous_variables)
  # Direct shock input survives setClosure(). In particular, legacy
  # inference would add a retired variable back to the base closure.
  direct = model$variableValues
  retired = which(tolower(names(direct)) %in% retired_variables)
  if (length(retired)) {
    for (i in retired) {
      if (length(direct[[i]])) direct[[i]][] = NA
    }
    model$variableValues = direct
  }
  explicit = model$explicitShocks
  if (length(retired_variables) && length(explicit$labels)) {
    shock_variables = tolower(sub("\\[.*$", "", trimws(explicit$labels)))
    keep = !shock_variables %in% retired_variables
    if (any(!keep)) {
      sparse_set_shocks_state(model, list(labels = explicit$labels[keep],
                                         values = explicit$values[keep]))
    }
  }
  invisible(NULL)
}

.closure_swap = function(model, makeEndogenous, makeExogenous) {
  .gemodelr_require_runtime(model, "swapClosure", model$loadedEngine)
  if (!length(model$closure)) stop("Call setClosure() before swapClosure()", call. = FALSE)
  if (!is.character(makeEndogenous) || !is.character(makeExogenous) ||
      !length(makeEndogenous) || length(makeEndogenous) != length(makeExogenous) ||
      anyNA(c(makeEndogenous, makeExogenous))) {
    stop("Supply equal, nonempty vectors of indexed coordinate labels", call. = FALSE)
  }
  index = .closure_index(model)
  a = .closure_coordinates(makeEndogenous, index)
  b = .closure_coordinates(makeExogenous, index)
  if (anyDuplicated(c(a$position, b$position))) {
    stop("Duplicate coordinate in closure swap", call. = FALSE)
  }
  old = model$.closureSwaps
  changed = c(old$endo, old$exo)
  if (!all(xor(a$exogenous, a$label %in% changed)) ||
      any(xor(b$exogenous, b$label %in% changed))) {
    stop("Swap requires currently exogenous then currently endogenous coordinates",
         call. = FALSE)
  }
  shocks = sparse_resolve_shocks(model, model$sparseState, index)
  if (any(a$position %in% shocks$positions)) {
    stop("Clear the nonzero shock before making its coordinate endogenous",
         call. = FALSE)
  }
  # Cancel reversed exceptions, including swaps between two mixed arrays.
  endo = c(setdiff(old$endo, b$label), a$label[a$exogenous])
  exo = c(setdiff(old$exo, a$label), b$label[!b$exogenous])
  swaps = if (length(endo)) list(endo = endo, exo = exo) else list()
  replacement = sparse_rebuild_columns(index, model$closure, swaps)
  if (identical(model$loadedEngine, "sparse")) model$sparseIndex = replacement
  model$.closureSwaps = swaps
  model$sparseState$.emission_cache = NULL
  model$sparseState$.solver_cache = list()
  model$solution = numeric()
  model$compactOutput = list()
  model$.postsimRecord = list()
  model$lastDiagnostics = list()
  invisible(model)
}
