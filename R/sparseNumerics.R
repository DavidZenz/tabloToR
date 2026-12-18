# Keep norms factored until a ratio has been formed. The Euclidean norm
# itself need not be representable even when every entry and the ratio are.
sparse_l2_parts = function(value) {
  if (any(!is.finite(value))) {
    stop("Norm received non-finite values", call. = FALSE)
  }
  scale = if (length(value)) max(abs(value)) else 0
  list(scale = scale, unit = if (scale == 0) 0 else
    sqrt(sum((value / scale)^2)))
}

sparse_scaled_l2 = function(value) {
  parts = sparse_l2_parts(value)
  parts$scale * parts$unit
}

# A zero right hand side requires an exactly zero residual. Keep the
# numerator and denominator factored even for subnormal shocks.
sparse_relative_l2 = function(residual, rhs, absolute_floor = 0) {
  r = sparse_l2_parts(residual)
  b = sparse_l2_parts(rhs)
  if (r$scale == 0) return(0)
  if (b$scale == 0 && absolute_floor == 0) return(Inf)
  common = max(absolute_floor, r$scale, b$scale)
  ratio = ((r$scale / common) * r$unit) /
    max(absolute_floor / common, (b$scale / common) * b$unit)
  if (ratio == 0) .Machine$double.xmin * .Machine$double.eps else ratio
}

sparse_compound_percent = function(value, current) {
  if (any(!is.finite(value)) || any(!is.finite(current))) {
    stop("Compounded changes contain non-finite values", call. = FALSE)
  }
  result = value + current + value * (current / 100)
  result[value == -100 | current == -100] = -100
  if (any(!is.finite(result))) {
    stop("Compounded changes contain non-finite values", call. = FALSE)
  }
  result
}

sparse_remaining_percent = function(total, applied) {
  if (any(!is.finite(total)) || any(!is.finite(applied))) {
    stop("Remaining shocks contain non-finite values", call. = FALSE)
  }
  # Add before dividing: 1 + applied / 100 loses accuracy near -100%.
  base = (100 + applied) / 100
  remaining = (total - applied) / base
  remaining[base == 0 & total == applied] = 0
  if (any(!is.finite(remaining))) {
    stop("Remaining shocks cannot be represented as finite changes",
         call. = FALSE)
  }
  remaining
}

.remaining_shock_changes = function(total, applied, ordinary) {
  remaining = total - applied
  percent = !ordinary
  remaining[percent] = sparse_remaining_percent(total[percent], applied[percent])
  if (any(!is.finite(remaining))) {
    stop("Remaining shocks cannot be represented as finite changes",
         call. = FALSE)
  }
  remaining
}

.accumulate_shock_changes = function(applied, current, ordinary) {
  result = applied + current
  percent = !ordinary
  result[percent] = sparse_compound_percent(applied[percent], current[percent])
  if (any(!is.finite(result))) {
    stop("Accumulated shocks contain non-finite changes", call. = FALSE)
  }
  result
}

sparse_compound_rows = function(value) {
  result = setNames(numeric(nrow(value)), rownames(value))
  for (column in seq_len(ncol(value))) {
    result = sparse_compound_percent(result, value[, column])
  }
  result
}

# Schur and BTF blocks are already scaled by their respective builders.
# Never pass a suspect factor on to a native solve or the zero-RHS shortcut.
.checked_block_lu = function(block, order) {
  factor = Matrix::lu(Matrix::drop0(block), order = order)
  pivots = abs(Matrix::diag(factor@U, names = FALSE))
  scale = max(pivots, abs(block@x))
  if (!length(pivots) || !is.finite(scale) || scale == 0 ||
      min(pivots) / scale < 1e-12) {
    stop("Singular or ill-conditioned block. Check closure rank and units.",
         call. = FALSE)
  }
  factor
}

# A small LU pivot can reflect the choice of units. For a suspect
# factorization only, retry with scaled equations and unknowns. Keep the
# check on the original, unscaled residual before applying any updates.
.pivot_checked_solution = function(A, rhs, factor, order = NULL) {
  limit = 1e-12
  d = abs(Matrix::diag(factor@U, names = FALSE))
  if (!length(d) || any(!is.finite(d)) || any(d == 0)) {
    stop("Missing or invalid LU pivots", call. = FALSE)
  }
  # Comparing pivots only to other pivots misses a nearly dependent
  # column when its units magnify both the column and the final pivot.
  magnitude = max(max(d), Matrix::norm(A, type = "M"))
  if (!is.finite(magnitude)) stop("Invalid matrix scale", call. = FALSE)
  if (min(d) / magnitude >= limit) {
    return(as.numeric(Matrix::solve(factor, as.numeric(rhs), tol = limit)))
  }

  # Balance geometric means of the stored nonzero entries. Multiplying
  # an equation or changing a column's units adds a row or column offset
  # to the log magnitudes. Fit those offsets by alternating averages.
  B = Matrix::drop0(methods::as(A, "generalMatrix"))
  if (!inherits(B, "dgCMatrix")) B = methods::as(B, "CsparseMatrix")
  if (!inherits(B, "dgCMatrix") || !all(is.finite(B@x))) {
    stop("Expected a finite real compressed sparse matrix", call. = FALSE)
  }
  pattern = B
  pattern@x = log2(abs(B@x))
  byRow = Matrix::rowSums(pattern)
  byColumn = Matrix::colSums(pattern)
  pattern@x = rep(1, length(pattern@x))
  rowCount = Matrix::rowSums(pattern)
  columnCount = Matrix::colSums(pattern)
  if (any(rowCount == 0) || any(columnCount == 0)) {
    stop("Cannot scale an empty equation or column", call. = FALSE)
  }
  logColumns = numeric(ncol(B))
  for (pass in seq_len(12L)) {
    logRows = (byRow - as.numeric(pattern %*% logColumns)) / rowCount
    fromRows = as.numeric(Matrix::crossprod(pattern, logRows))
    logColumns = (byColumn - fromRows) / columnCount
  }
  rows = 2^logRows
  columns = 2^logColumns
  inverse = c(1 / rows, 1 / columns)
  if (any(!is.finite(inverse)) || any(inverse <= 0)) {
    stop("Cannot represent the equation or column scaling", call. = FALSE)
  }
  B = Matrix::Diagonal(x = 1 / rows) %*% B %*% Matrix::Diagonal(x = 1 / columns)
  if (any(!is.finite(B@x)) || any(B@x == 0) || length(B@x) != length(pattern@x)) {
    stop("Invalid coefficient after rescaling", call. = FALSE)
  }
  refactor = if (is.null(order)) Matrix::lu(B) else Matrix::lu(B, order = order)
  pivots = abs(Matrix::diag(refactor@U, names = FALSE))
  if (any(!is.finite(pivots)) || min(pivots) < limit * max(pivots, abs(B@x))) {
    stop("Small pivot after balancing the equations", call. = FALSE)
  }
  y = Matrix::solve(refactor, as.numeric(rhs) / rows, tol = limit)
  as.numeric(y) / columns
}
