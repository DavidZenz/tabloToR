#!/usr/bin/env Rscript
# Development only. Generate a proposal without writing a decision or changing
# the approved oracle. Run from the repository root with full Git history.

proposalGit = function(...) {
  output = suppressWarnings(system2(provenance_git_executable(),
    vapply(c(...), shQuote, ""), stdout = TRUE, stderr = FALSE))
  if (!is.null(attr(output, "status"))) stop("Missing development history")
  output
}

# Preserve the recorded trace alongside the first occurrence of this key.
# A correction without any expression change still requires a new decision.
proposalCorrectTraces = function(ledger, prior, inventory, first) {
  stopifnot(length(first) == nrow(ledger))
  before = match(provenance_key_frame(ledger), provenance_key_frame(prior))
  ids = which(!is.na(before) & ledger$first_local_commit != first)
  if (!length(ids)) return(ledger)
  old = prior[before[ids], , drop = FALSE]
  ledger$first_local_commit[ids] = first[ids]
  same = old$expression_hash == ledger$expression_hash[ids]
  ledger$status[ids[same]] = "metadata-review-required"
  ledger$reviewer[ids] = ""
  ledger$review_date[ids] = ""
  ledger$evidence[ids] = sprintf(
    "source-lines:%d-%d; previous-expression:%s; prior-trace:%s; first-key:%s",
    inventory$line_start[ids], inventory$line_end[ids], old$expression_hash,
    old$first_local_commit, first[ids]
  )
  ledger
}

proposalLedger = function(inventory, prior, introductions, recommendations = NULL) {
  ledger = provenance_build_ledger(inventory, prior)
  before = match(provenance_key_frame(ledger), provenance_key_frame(prior))
  added = is.na(before)
  stopifnot(length(introductions) == sum(added))
  ledger$first_local_commit[added] = introductions
  ledger$contributors[added] = ""
  ledger$notes[added & ledger$symbol != "@generated"] =
    "Confirm origin, contributors and terms. See the separate Git evidence."
  # These are recommendations for specific revisions. Never infer ownership
  # or extend a technical recommendation to a later edit of the same symbol.
  if (!is.null(recommendations)) {
    if (anyDuplicated(recommendations$key) ||
        any(!recommendations$proposal %in% c("new-independent", "unknown")) ||
        any(!nzchar(trimws(recommendations$basis)))) stop("Invalid addition review")
    ids = match(provenance_key_frame(ledger), recommendations$key)
    applies = added & !is.na(ids) &
      ledger$expression_hash == recommendations$expression_hash[ids] &
      ledger$first_local_commit == recommendations$introduction[ids]
    rows = recommendations[ids[applies], , drop = FALSE]
    ledger$classification[applies] = rows$proposal
    ledger$notes[applies] = paste(rows$scope, rows$basis, sep = ". ")
  }

  # Retain both retired keys in the transition. A replacement has its own
  # first appearance, even when it continues the predecessors' lineage.
  path = "R/tabloToStatements.R"
  scanner = which(added & ledger$path == path & ledger$symbol == "fileToStatements")
  if (length(scanner)) {
    old = prior[prior$path == path & prior$symbol %in% c("cleanLine", "fileToLines"), ]
    origin = c("upstream_repository", "upstream_commit", "upstream_path")
    if (nrow(old) != 2L || nrow(unique(old[origin])) != 1L ||
        !all(startsWith(old$classification, "inherited-"))) stop("Check scanner lineage")
    ledger[scanner, origin] = old[1L, origin]
    ledger$classification[scanner] = "inherited-modified"
    ledger$notes[scanner] = "Replaces cleanLine and fileToLines. See RECONCILIATION.md."
  }
  ledger
}

proposalChanges = function(prior, ledger, inventory) {
  delta = provenance_changes(prior, ledger)
  keys = delta$key
  before = delta$before
  after = delta$after
  old = prior[before, ]
  new = ledger[after, ]
  source = inventory[match(keys, provenance_key_frame(inventory)), ]
  change = delta$change
  change[change == "expression-hash-changed"] = "changed"
  rows = data.frame(key = keys, change = change, old_hash = old$expression_hash,
    proposed_hash = new$expression_hash, prior_classification = old$classification,
    proposed_classification = new$classification,
    current_lines = ifelse(is.na(after), "", paste(source$line_start, source$line_end, sep = "-")),
    prior_evidence = old$evidence, prior_commit = old$first_local_commit,
    proposed_commit = new$first_local_commit, git_line_trace = source$first_local_commit,
    git_authors = source$contributors, decision = "pending", reviewer = "", review_date = "",
    stringsAsFactors = FALSE)
  rows[is.na(rows)] = ""
  rows
}

# Only zero-context patches identify changed lines by their hunk ranges.
# Confirm the body counts before expanding ranges, even for generated files.
proposalDiffLines = function(patch, path, emptyFile = FALSE) {
  invalid = function() stop("Expected a zero-context text diff for ", path, call. = FALSE)
  result = list(prior = integer(), current = integer())
  headers = grep("^@@", patch)
  if (!length(headers)) {
    if (emptyFile) return(result)
    invalid()
  }
  pattern = "^@@ -([0-9]+)(,[0-9]+)? [+]([0-9]+)(,[0-9]+)? @@( |$)"
  groups = regmatches(patch[headers], regexec(pattern, patch[headers]))
  ends = c(headers[-1L], length(patch) + 1L)
  for (i in seq_along(headers)) {
    h = groups[[i]]
    if (!length(h)) invalid()
    start = as.integer(h[c(2L, 4L)])
    counts = sub("^,", "", h[c(3L, 5L)])
    counts = as.integer(ifelse(nzchar(counts), counts, "1"))
    body = patch[headers[i] + seq_len(ends[i] - headers[i] - 1L)]
    # Git marks a missing final newline with a separate backslash line.
    body = body[!startsWith(body, "\\ ")]
    if (anyNA(c(start, counts)) || !length(body) || any(start == 0L & counts > 0L) ||
        sum(counts) != length(body) || sum(startsWith(body, "-")) != counts[1L] ||
        sum(startsWith(body, "+")) != counts[2L]) invalid()
    for (side in 1:2) {
      result[[side]] = c(result[[side]], seq.int(start[side], length.out = counts[side]))
    }
  }
  result
}

# Compare raw runtime files even where the extractor finds no changed symbol.
# The historical bytes are reconstructed from Git, not called an approved
# manifest. Keep old and new line numbers in their respective coordinates.
proposalFileChanges = function(base, manifest, inventory) {
  paths = manifest$path[grepl("^(R|src|inst/cpp)/", manifest$path)]
  prior = proposalGit("ls-tree", "-r", "--name-only", base, "--", "R", "src", "inst/cpp")
  snapshot = tempfile()
  on.exit(unlink(snapshot))
  outside = data.frame(path = character(), side = character(), line = integer(),
                       text = character(), stringsAsFactors = FALSE)
  changes = data.frame(path = character(), change = character(), prior_sha256 = character(),
                       current_sha256 = character(), outside_lines = integer(),
                       decision = character(), stringsAsFactors = FALSE)
  for (path in sort(union(prior, paths), method = "radix")) {
    old = current = ""
    if (path %in% prior) {
      provenance_blob(".", base, path, snapshot)
      old = phase02_original_sha256_file(snapshot)
    }
    if (path %in% paths) current = manifest$sha256[match(path, manifest$path)]
    if (old == current) next
    state = if (!nzchar(old)) "added" else if (!nzchar(current)) "removed" else "changed"
    inputs = c(if (nzchar(old)) snapshot, if (nzchar(current)) path)
    sizes = file.size(inputs)
    for (file in inputs) {
      if (any(readBin(file, "raw", file.size(file)) == as.raw(0L))) {
        stop("Binary source requires separate review: ", path, call. = FALSE)
      }
    }
    patch = proposalGit("diff", "--no-ext-diff", "--no-textconv", "--no-color",
                        "--no-renames", "--text", "--inter-hunk-context=0",
                        "--diff-algorithm=myers", "--indent-heuristic",
                        "-U0", base, "--", path)
    changed = proposalDiffLines(patch, path, emptyFile = all(sizes == 0))
    start = nrow(outside)
    if (!path %in% c("R/RcppExports.R", "src/RcppExports.cpp")) {
      for (side in c("prior", "current")) {
        before = side == "prior"
        lines = changed[[side]]
        if (!length(lines)) next
        file = if (before) snapshot else path
        spans = if (!grepl("[.](r|c|cc|cpp|cxx|h|hpp)$", path, ignore.case = TRUE)) {
          NULL
        } else if (before) provenance_file_rows(file, path) else inventory[inventory$path == path, ]
        if (!is.null(spans) && nrow(spans) > 0L) {
          for (i in which(spans$symbol != "@file")) {
            lines = lines[lines < spans$line_start[i] | lines > spans$line_end[i]]
          }
        }
        if (length(lines)) {
          outside = rbind(outside, data.frame(path = path, side = side, line = lines,
            text = readLines(file, warn = FALSE, encoding = "UTF-8")[lines],
            stringsAsFactors = FALSE))
        }
      }
    }
    changes = rbind(changes, data.frame(path = path, change = state, prior_sha256 = old,
      current_sha256 = current, outside_lines = nrow(outside) - start, decision = "pending",
      stringsAsFactors = FALSE))
  }
  list(files = changes, outside = outside)
}

proposalTables = function() {
  base = provenance_review_base(".")
  paths = c("R", "src", "inst/cpp", "docs/provenance/PROVENANCE.csv",
            "docs/provenance/EXPECTED-KEYS.csv", "docs/provenance/INVENTORY-REVIEW.csv",
            "docs/provenance/ATTRIBUTION.md")
  if (length(base) != 1L || !identical(proposalGit("rev-parse", "--is-shallow-repository"), "false") ||
      length(proposalGit("status", "--porcelain", "--untracked-files=all", "--", paths))) {
    stop("Full history and clean implementation and historical inputs required")
  }
  manifest = sourceReviewManifest(".")
  if (length(proposalGit("diff", "--name-only", base, "--", "docs/provenance/PROVENANCE.csv",
                         "docs/provenance/EXPECTED-KEYS.csv", "docs/provenance/INVENTORY-REVIEW.csv"))) {
    stop("Proposal requires the approved ledger, history and oracle at the review base")
  }
  prior = provenance_read_csv("docs/provenance/PROVENANCE.csv", provenance_columns)
  expected = provenance_read_csv("docs/provenance/EXPECTED-KEYS.csv", c("path", "symbol"))
  provenance_validate_keys(prior, expected)
  provenance_validate_review_fields(prior)
  provenance_validate_origins(".", prior)
  rights = release_gate_single_markers(readLines("docs/provenance/RIGHTS.md"),
    c("Upstream-Repository", "Upstream-Commit"))
  attribution = release_gate_validate_attribution(normalizePath("."), rights,
    list(inventory = prior, current_inventory = prior,
         inventory_path = "docs/provenance/PROVENANCE.csv",
         artifact_keys = provenance_key_frame(prior)), character())
  if (!is.null(attribution$error)) stop("Check historical attribution and inventory bindings")
  inventory = provenance_collect_sources(".", include_git = TRUE)
  keys = provenance_key_frame(inventory)
  if (anyDuplicated(keys) || any(!grepl("^[0-9a-f]{40}$", inventory$first_local_commit))) {
    stop("Ambiguous inventory or missing Git history")
  }
  added = !keys %in% provenance_key_frame(prior)
  first = provenance_first_commits(".", inventory, prior, base)
  recommendations = provenance_read_csv("docs/provenance/ADDITION-REVIEW.csv",
    c("key", "expression_hash", "introduction", "scope", "proposal", "basis"))
  proposed = proposalLedger(inventory, prior, first[added], recommendations)
  proposed = proposalCorrectTraces(proposed, prior, inventory, first)
  fileChanges = proposalFileChanges(base, manifest, inventory)
  changes = proposalChanges(prior, proposed, inventory)
  corrected = nzchar(changes$prior_commit) & nzchar(changes$proposed_commit) &
    changes$prior_commit != changes$proposed_commit
  roles = attribution$roles
  citations = unique(trimws(unlist(strsplit(roles$evidence_keys, ";", fixed = TRUE))))
  if (!length(citations) || !all(citations %in% keys)) stop("Review attribution citations")
  sourceReviewCompare(".", manifest)
  list("SOURCE-MANIFEST.csv" = manifest, "INVENTORY.csv" = inventory,
       "EXPECTED-KEYS.csv" = inventory[c("path", "symbol")], "PROVENANCE.csv" = proposed,
       "TRANSITION.csv" = changes[changes$change != "same", ],
       "HISTORY-APPEND.csv" = provenance_history_rows(prior, proposed, inventory),
       "FILE-CHANGES.csv" = fileChanges$files,
       "OUTSIDE-SYMBOLS.csv" = fileChanges$outside,
       "LOCATIONS.csv" = changes[changes$change == "same",
         c("key", "prior_evidence", "current_lines", "proposed_hash")],
       "KEY-LINEAGE.csv" = changes[corrected, c("key", "prior_commit", "proposed_commit",
         "git_line_trace", "prior_evidence", "current_lines", "change")],
       "CITATIONS.csv" = changes[match(citations, changes$key), ],
       "REVISIONS.csv" = data.frame(ledger = base,
         implementation = proposalGit("log", "-1", "--format=%H", "--", "R", "src", "inst/cpp")))
}

proposalPacket = function(mode, path) {
  verify = identical(mode, "--verify")
  destination = file.path(normalizePath(dirname(path), mustWork = TRUE), basename(path))
  if (!mode %in% c("--propose", "--verify") || !nzchar(basename(path)) ||
      basename(path) %in% c(".", "..") || startsWith(destination, paste0(getwd(), "/")) ||
      isTRUE(nzchar(Sys.readlink(destination), keepNA = TRUE)) ||
      (verify && !dir.exists(destination)) || (!verify && file.exists(destination))) {
    stop("Choose a private directory outside the source. Proposals require a new directory.")
  }
  tables = proposalTables()
  hash = phase02_original_sha256_file
  if (verify) {
    files = list.files(destination, all.files = TRUE, no.. = TRUE)
    paths = file.path(destination, files)
    if (!setequal(files, c(names(tables), "SHA256SUMS")) ||
        any(nzchar(Sys.readlink(paths))) || !all(utils::file_test("-f", paths))) {
      stop("Invalid proposal contents")
    }
  } else if (!dir.create(destination, mode = "0700")) stop("Cannot create proposal")
  tmp = tempfile()
  on.exit(unlink(tmp))
  sums = character()
  for (name in names(tables)) {
    file = file.path(destination, name)
    utils::write.csv(tables[[name]], if (verify) tmp else file, row.names = FALSE, na = "")
    digest = hash(file)
    if (verify && hash(tmp) != digest) stop("Proposal mismatch in ", name)
    sums = c(sums, paste0(digest, "  ", name))
  }
  checks = file.path(destination, "SHA256SUMS")
  if (verify) {
    if (!identical(readLines(checks), sums)) stop("Proposal checksums differ")
  } else writeLines(sums, checks)
  cat(if (verify) "Verified" else "Proposed", nrow(tables$PROVENANCE.csv), "entries and",
      nrow(tables$TRANSITION.csv), "pending symbol decisions. No approvals issued.\n")
  if (!is.null(tables[["FILE-CHANGES.csv"]])) cat(nrow(tables[["FILE-CHANGES.csv"]]), "file changes.\n")
}

if (sys.nframe() == 0L) {
  args = commandArgs(TRUE)
  if (length(args) != 2L) stop("Use --propose NEW_PRIVATE_DIR or --verify PRIVATE_DIR")
  source("tools/provenance_inventory.R")
  source("tools/source_review.R")
  source("tools/check_release_gates.R")
  source("inst/tools/refresh_phase02_baselines.R")
  proposalPacket(args[1], args[2])
}
