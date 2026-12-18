# Provenance proposal for the GTAP and solver changes

This private engineering note covers the transition from the ledger at
`1901e60` to the implementation at `c7af6ab`. Decisions on the new expressions,
roles and rights remain pending. [The attribution contract](ATTRIBUTION.md)
still describes the historical 347 entries.

## Upstream lineage

The historical upstream reference is `7e063c6`. Keep the upstream record for
all 28 inherited definitions with changed expressions. Fourteen were already
classified as modified. Propose `inherited-modified` for these other fourteen.

| Area | Formerly identical definitions |
| --- | --- |
| Equation generation | `generateEquationLevels`, `generateEquationCoefficientMatrix`, `generateEquationCoefficients`, `getVarCoef` |
| Data, sets and skeletons | `toVector`, `generateReads`, `generateSets`, `generateSkeleton` |
| Statement parsing | `generateParsedInput`, `generateParsedInputEquation`, `readFirstWord`, `tabloToStatements` |
| Updates and variables | `generateUpdates`, `generateVariables` |

Nine of the other inherited definitions still match upstream exactly. In
`R/main.R` the historical whole-file entry differs from upstream only in the
package name in a commented example. Retain the prior decision with that
exception documented. The ledger hash for this file still matches the source.

### Replacement scanner and removals

Commit `6b00b0a` replaced `cleanLine` and `fileToLines` with
`fileToStatements` in `R/tabloToStatements.R`. All three operate on the
same input conventions, including lowercasing, comment delimiters and
bracket and conditional normalization. The new implementation tokenizes
delimiters once and tracks quoting and nested comments. Preserve both
predecessor keys and their hashes in the transition. Propose inherited
modification for this scanner, subject to review of the rewrite.

Keep `legacy_shocks_from_explicit` with its replacement shock resolution
logic in `c23284a`. Two equation subset helpers disappeared in `1a0f3da`
and `sparse_set_global_value` disappeared with batched updates in `89a2a7c`.
Retire those keys from the proposed active set. Their historical evidence
remains in the prior ledger and review history.

## Classification recommendations

The [addition review](ADDITION-REVIEW.csv) records a technical recommendation
for each of the 112 additions other than the replacement scanner. Apply it only
when the key, first appearance and current expression hash all agree. Leave
authorship, ownership, license basis and reviewer decisions open for additions.

| Scope | Rows | Proposed handling |
| --- | ---: | --- |
| Earlier development | 69 | Local implementation already present on master at `830c2be`. Retain the source trail for extracted helpers. |
| Saved native patch | 5 | The integration diffs at `198bfcb` match the pre-existing local solver patch. Keep the two physical copies of each tiled LU helper separate. |
| Feature implementation | 16 | Local solver, memory, shock handling and diagnostic changes. |
| GTAP workflow | 12 | Propose ten local helpers. Keep the closure selection and the balance identities open. |
| Indexed closure | 9 | Propose local implementation. Document the reference swap workflow alongside the public method and transaction. |
| Partial blocks | 1 | Propose local implementation with the partial-block comparison recorded as design evidence. |

The evidence supports 110 provisional `new-independent` recommendations.
Six of the twenty newly classified entries retain explicit workflow notes
for the swap method and transaction, partial blocks, tariff calculation,
helper selection and database export. The closure list and balance checks
stay `unknown`. None has an accepted disposition. A local
implementation can still incorporate earlier work. For example, the
introduction of `.normalize_tablo_operators` shares 232 consecutive parsed
tokens with `normalizeTabloExpression`. The introduction of `.tablo_qualifiers`
shares 77 with the intermediate `.tablo_formula_qualifiers`.

## Generated code and file coverage

Both generated wrappers reproduce byte for byte with the 11 annotated
functions in `src` alone. The two extra annotations in the installed
elimination mirror do not generate package wrappers. Correct both generator
notes with explicit metadata decisions and retain each installed definition
in the source inventory. The wrapper expression hashes are unchanged.

The proposed transition has 113 additions, 144 changed expressions, six
retirements and 22 metadata corrections. These correct 20 first appearances
and two generator notes. The 175 other entries retain their historical fields. Compare the raw runtime files to `1901e60` as well. A
field declaration or backend callback can change without altering a symbol
hash. The file delta records those changes even with an empty symbol queue.

## Key introductions and predecessor history

The candidate corrects 41 earlier first-commit references. Twenty-one of
these keys already require an expression decision. Of the 41 traces, 36
predate the indexed key and five refer to a later wrapper or split. The
packet preserves the historical reference in `KEY-LINEAGE.csv`. The pinned
ledger and its history remain unchanged.

- The package rename in `f55f782` accounts for twelve entries. Preserve
  the earlier native and R predecessor names and commits alongside the
  current names. The earlier names use the former package prefix.
- The initial class file predates `GEModel$estimateMemory`. The first
  implementation is in `8c26415`. Reassess the earlier contributor field
  from the method itself. Keep Git line traces distinct from ownership.
- `sparse_solve_model` appeared in `8c26415` and split into a wrapper and
  implementation in `22c2ef2`. Keep both revisions in the review.
- Four role citations need this context. They cover `loadTablo`,
  `solveModel`, `sparse_solve_model` and `GEModelR_schur_accumulate_global`.
  Retain the prior attribution while the updated evidence is reviewed.

## GTAP design inputs

The supplied *GTAP in R: examples* (Polish Economic Institute, December 2026)
informed the comparison and workflow design. The reference describes GTAP v7
with GTAP 12 data. Treat the following as design inputs to review separately
from the older upstream clearance.

| Reference | GEModelR scope | What to check |
| --- | --- | --- |
| `common/gtap_lib.R` and `examples/1_small_example.R` | `R/closure.R`, `GEModel$gtap` and `R/gtap.R` | Coordinate swaps and the same set of 53 standard closure names, ordered differently. Both GEModelR engines implement swaps. |
| Balance checks in `common/gtap_lib.R` | `R/gtapBalance.R` | The seven identities cover imports, domestic supply, zero profit, CIF, margins, income and saving versus investment. GEModelR checks labelled axes and margins by commodity. |
| `examples/2_tariff_coalition.R` and the reference database writer | `R/gtap.R` and `vignettes/gtap-scenarios.Rmd` | Tariff scenarios and updated data. GEModelR derives the header mapping from READ statements. |
| `examples/3_quota.R` | `vignettes/gtap-quota.Rmd` | The reference calibrates a selective wedge. GEModelR demonstrates inverse response, closure swaps and replay. |
| `common/solver_override.R` and the reduction scripts | `GEModel$generateSolution` and sparse solver changes | The longest shared R token sequence also exists in the original upstream method. Review the later solver changes on their own evidence. |

The comments in the supplied `common/gtap_lib.R` identify further sources.

- Line 28 points to `gtaptoR/run_scenario.R` for the closure. All 53 names
  resolve to declarations in the supplied model. Grouping the five numbered
  `pe` and `qes` equations at lines 2286–2335 by family gives 210 equation
  families for 263 variables. The 53 remaining names match both lists in
  different orders. The private comparison harness directly used the reference
  list. Confirm the basis of the selection for GEModelR. The same selection appeared
  in GEModelR's `.gtap_standard_closure` at `ad7f600` before being extracted
  into `.gtap_standard_variables` at `421ffa1`. Confirm how the selection
  was made. The cited scenario script was absent from the supplied files.
- Lines 342–344 credit a methodological reviewer's script for the accounting
  checks. That script was also absent. The supplied model contains domestic,
  CIF, transport-margin and import checks at `common/tab/gtapv7.tab` lines
  5268, 5279, 5290 and 5301. Input costs and supplier output at 619–629 and
  1266 support zero profit. Income follows from 719, 730–826 and 1371–1399.
  Saving and investment follow from 841–851 and 2776–2796. Confirm the source
  of the seven checks in this order and any calculation or text adapted.
- Lines 11–13 discuss solver origins and partial blocks after swaps. Review
  the paired-equation and column-support logic in `.sparse_match_swapped_columns`
  with `sparse_exact_structured_solve` and `sparse_gtap_elimination_partition`.

The comparison found no long new contiguous R token match attributable to
these scripts. A token comparison cannot establish independent creation or
permission. Confirm the original basis for the closure list and accounting
conventions, any adapted implementation or example text, and any associated
credit and terms before accepting those entries. Keep the supplied scripts,
inputs and results outside the repository.

## Attribution and review order

Review `GEModel$loadTablo`, `GEModel$solveModel` and `processTablo` for the
existing upstream author credit. Review `sparse_compile_spec` and
`GEModelR_schur_accumulate_global` for the existing post-baseline credit.
The cited `R/sparseSolver.R::sparse_solve_model` has moved without changing
expression. Distinguish it from the changed wrapper in `R/zzzSparseSchurCpp.R`.
The proposal lists current locations and both hashes for all six citations.

For additions, check the first appearance of the key alongside line history.
A shared delimiter or extracted helper can lead back to an older commit.
Keep Git authors separate from evidence of authorship and ownership. Review
whole-file changes too, especially closure state, backend registration,
the native LU status enum and tile size in both source copies.

Use the [private proposal workflow](../../tools/release/README.md#provenance-proposal).
Preserve every accepted transition. Reconcile decisions on removals, new
rows and changed hashes before updating the approved keys, ledger, review
history, attribution snapshot and source manifest.
