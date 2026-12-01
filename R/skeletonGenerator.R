.tablo_parse_mapping = function(statement) {
  if (statement$class != "mapping") return(NULL)
  pattern = paste0("^([a-z][a-z0-9_.]*)\\s+from\\s+",
                   "([a-z][a-z0-9_.]*)\\s+to\\s+([a-z][a-z0-9_.]*)\\b")
  command = statement$parsed$equation
  parts = regmatches(command, regexec(pattern, command))[[1L]]
  if (!length(parts)) return(NULL)
  list(name = parts[[2L]], from = parts[[3L]], to = parts[[4L]])
}

.tablo_mark_mappings = function(statements) {
  mappings = list()
  for (id in seq_along(statements)) {
    statement = statements[[id]]
    if (statement$class == "mapping") {
      mapping = .tablo_parse_mapping(statement)
      if (is.null(mapping)) stop("Invalid TABLO MAPPING declaration", call. = FALSE)
      mappings[[mapping$name]] = mapping
      statements[[id]]$mapping = mapping
    } else if (length(mappings) && statement$class %in% c("formula", "read", "update")) {
      target = sub("^([a-z][a-z0-9_.]*).*$", "\\1", statement$parsed$equation)
      statements[[id]]["mapping"] = list(mappings[[target]])
    }
  }
  statements
}

.tablo_mapping_declaration = function(mapping) {
  from = as.name(mapping$from)
  call("=", as.name(mapping$name),
       call("array", NA_integer_, call("length", from),
            call("setNames", call("list", from), mapping$from)))
}

.tablo_mapping_values = function(value, destination, mapping) {
  if (is.character(value)) {
    ordinal = match(tolower(value), tolower(destination))
  } else if (is.numeric(value) && !is.complex(value)) {
    ordinal = rep(NA_integer_, length(value))
    valid = is.finite(value) & value == trunc(value) &
      value >= 1 & value <= length(destination)
    ordinal[valid] = as.integer(value[valid])
  } else {
    ordinal = rep(NA_integer_, length(value))
  }
  if (anyNA(ordinal)) {
    stop(sprintf("TABLO MAPPING %s assigns an invalid member of SET %s",
                 mapping$name, mapping$to), call. = FALSE)
  }
  ordinal
}

.tablo_postsim_structure = function(statement) {
  if (!isTRUE(statement$postsim)) return(NULL)
  expression = switch(statement$class,
    set = processSetStatement(statement),
    coefficient = if (!grepl("^mapping\\s", statement$parsed$equation))
      processCoefficientStatement(statement),
    mapping = .tablo_mapping_declaration(statement$mapping),
    read = processReadStatement(statement)
  )
  if (is.character(expression)) str2lang(expression) else expression
}

generateSkeleton = function(statements) {
  toRet = list('"/" <- .tablo_divide')
  for (s in statements) {
    if (!is.null(s$setup_formula)) {
      toRet[[length(toRet) + 1L]] = bquote(
        .sparse_setup_formula(.(s$setup_formula), environment())
      )
    } else if (s$class == "assertion" && !isTRUE(s$postsim)) {
      assertion = .compile_tablo_assertion(s)
      toRet[[length(toRet) + 1L]] = bquote(.check_tablo_assertions(
        list(.(assertion)), as.list(environment(), all.names = TRUE),
        phase = "source"
      ))
    } else if (s$class == 'set')
      toRet[[length(toRet) + 1]] = processSetStatement(s)
    else if (s$class == 'formula') {
      toRet[[length(toRet) + 1]] = processFormulaStatement(s)
    }
    else if (s$class == 'coefficient') {
      toRet[[length(toRet) + 1]] = processCoefficientStatement(s)
    }
    else if (s$class == "mapping") {
      toRet[[length(toRet) + 1L]] = .tablo_mapping_declaration(s$mapping)
    }
    else if (s$class == 'read') {
      toRet[[length(toRet) + 1]] = processReadStatement(s)
    }
  }

  f = str2lang('function(data)return(data)')
  w = str2lang('within(data,{})')
  for (tr in toRet) {
    w[[3]][[length(w[[3]]) + 1L]] = if (is.call(tr)) tr else
      str2lang(paste(tr, collapse = ''))
  }

  f[[3]][[2]] = w

  return(eval(f))
}
