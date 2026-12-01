removeFunctions = function(exp) {
  return(str2lang(gsub('\\)', ']', gsub(
    '\\(', '[', deparse1(exp)
  ))))
}
.tablo_transform_unquoted = function(text, transform, quoted = identity) {
  literals = gregexpr('"(?:[^"\\\\]|\\\\.)*"|\'(?:[^\'\\\\]|\\\\.)*\'',
                      text, perl = TRUE)[[1L]]
  if (literals[[1L]] == -1L) return(transform(text))
  ends = literals + attr(literals, "match.length") - 1L
  gaps = substring(text, c(1L, ends + 1L), c(literals - 1L, nchar(text)))
  gaps = transform(gaps)
  paste0(gaps, c(quoted(substring(text, literals, ends)), ""), collapse = "")
}

.tablo_mask_literals = function(text) {
  .tablo_transform_unquoted(text, identity, function(x) strrep(" ", nchar(x)))
}

.tablo_parse_expression = function(text) {
  .tablo_unary_precedence(str2lang(text))
}

.tablo_unary_precedence = function(expr) {
  if (!is.call(expr)) return(expr)
  for (i in seq_along(expr)[-1L]) {
    if (!identical(expr[[i]], quote(expr = ))) {
      expr[i] = list(.tablo_unary_precedence(expr[[i]]))
    }
  }
  sign = expr[[1L]]
  if (length(expr) == 2L &&
      (identical(sign, as.name("-")) || identical(sign, as.name("+"))) &&
      is.call(expr[[2L]]) && identical(expr[[2L]][[1L]], as.name("^"))) {
    # TABLO applies unary signs before powers. R preserves explicit brackets
    # in the parse tree, so forms like -(x^2) retain their intended grouping.
    power = expr[[2L]]
    power[[2L]] = call("(", call(as.character(sign), power[[2L]]))
    return(power)
  }
  expr
}

correctFormula = function(formulaText, preserve_assignment = TRUE) {
  text = normalizeTabloExpression(if (is.character(formulaText)) {
    formulaText
  } else {
    deparse1(formulaText)
  })
  equality = "(?<![<>=!])=(?!=)"
  text = .tablo_transform_unquoted(text, function(x) chartr("[]", "()", x))
  assignment = NA_integer_
  if (isTRUE(preserve_assignment)) {
    masked = .tablo_mask_literals(text)
    marks = gregexpr(paste0("[()]|", equality), masked, perl = TRUE)[[1L]]
    tokens = substring(masked, marks, marks)
    depth = cumsum((tokens == "(") - (tokens == ")"))
    assignment = marks[tokens == "=" & depth == 0L][1L]
  }
  compare = function(x) gsub(equality, "==", x, perl = TRUE)
  if (is.na(assignment)) {
    text = .tablo_transform_unquoted(text, compare)
  } else {
    text = paste0(
      .tablo_transform_unquoted(substr(text, 1L, assignment - 1L), compare), "=",
      .tablo_transform_unquoted(substr(text, assignment + 1L, nchar(text)), compare)
    )
  }
  expr = normalizeIfCalls(.normalize_tablo_filtered_sums(.tablo_parse_expression(text)))
  functionToData(expr)
}

.tablo_sum_filter = function(domain) {
  if (!is.call(domain) || length(domain) < 2L) return(NULL)
  if (identical(domain[[1L]], as.name(":")) && is.name(domain[[2L]])) {
    return(list(set = domain[[2L]], condition = domain[[3L]]))
  }
  # R binds the colon more tightly than a comparison. Retain the remaining
  # operators when the set/condition separator is on their left operand.
  filter = .tablo_sum_filter(domain[[2L]])
  if (is.null(filter)) return(NULL)
  domain[[2L]] = filter$condition
  filter$condition = domain
  filter
}

.normalize_tablo_filtered_sums = function(expression) {
  if (!is.call(expression)) return(expression)
  if (identical(expression[[1L]], as.name("sum")) && length(expression) == 4L) {
    filter = .tablo_sum_filter(expression[[3L]])
    if (!is.null(filter)) {
      expression[[3L]] = filter$set
      expression[[4L]] = call("ifelse", filter$condition, expression[[4L]], 0)
    }
  }
  for (i in seq_along(expression)[-1L]) {
    expression[[i]] = .normalize_tablo_filtered_sums(expression[[i]])
  }
  expression
}

functionToData = function(exp) {
  dataNames = c('sum',
                'exp',
                'loge',
                'log',
                'sqrt',
                'abs',
                '=',
                '-',
                '+',
                '/',
                '*',
                '(',
                '==',
                '!=',
                '<',
                '>',
                '<=',
                '>=',
                '&',
                '|',
                '!',
                '^',
                'ifelse',
                'isin',
                'setpos')
  if (length(exp) == 1) {
    return(exp)
  } else    if (!(as.character(exp[[1]]) %in% dataNames)) {
    dataName = exp[[1]]
    exp[[1]] = as.name('[')

    for (c2 in length(exp):2) {
      exp[[c2 + 1]] = exp[[c2]]
    }

    exp[[2]] = dataName
    return(exp)
  }

  else{
    for (c1 in 1:length(exp)) {
      exp[[c1]] = functionToData(exp[[c1]])
    }
    return(exp)
  }
}
normalizeIfCalls = function(exp) {
  if (!is.language(exp) || is.name(exp) || length(exp) == 0L) return(exp)
  for (i in seq_along(exp)) {
    exp[[i]] = normalizeIfCalls(exp[[i]])
  }
  operator = tolower(as.character(exp[[1]]))
  if (operator %in% c("if", "ifelse")) {
    exp[[1]] = as.name("ifelse")
    if (length(exp) == 3L) exp[[4]] = 0
  }
  exp
}


generateSets = function(statements) {
  toRet = list()
  for (s in statements) {
    toRet[[length(toRet) + 1]] = processSetStatement(s)

  }

  f = str2lang('function(data)return(data)')
  w = str2lang('within(data,{})')
  for (tr in toRet) {
    w[[3]][[length(w[[3]]) + 1]] = if (is.call(tr)) tr else str2lang(tr)
  }

  f[[3]][[2]] = w

  return(eval(f))
}
