# Reproducible optimization measurements

`benchmark_optimization.R` measures the public `GEModel$solveModel()` workflow
and the native sparse-LU and regional Schur kernels using generated inputs.
No GTAP inputs are required. Each case runs in a fresh R process, with seed
20261017 and five measured repetitions by default. Native cases use one
warm-up; public cases reuse the loaded constant linear model and use three
warm-ups to complete bound-method JIT compilation before timing. Short calls
use fixed batches of calls to avoid millisecond timer quantization.

The public cases contain 8 or 1,024 independent equations with a known
solution, with detailed diagnostics both disabled and enabled. Native LU
cases use 512, 513 or 2,469 rows and 1, 64 or 256 right-hand sides. A diagonal
2,048-by-2,048 factor with 4,096 RHS columns stresses workspace memory.
The larger Schur case has four 512-row local blocks, eight 128-row regions,
four global positions and panel size 64. A separate four-thread run exercises
the OpenMP path. Native outputs are checked against independent Matrix solves
and explicit Schur subtraction, with maximum absolute error at most `1e-10`.

## Run a comparison

Install the before and after sources into separate libraries with the same
R, Matrix, Rcpp, compiler and BLAS. Use a Matrix version satisfying DESCRIPTION;
`--dependencies` can identify an additional library containing that version.
`--preclean` ensures header changes are recompiled. Build and installation are
separate from all reported execution times.

With an isolated dependency library, prefix install/build/check commands with
`R_LIBS=/path/to/dependency-library` and add
`--dependencies=/path/to/dependency-library` to each benchmark command below.

```sh
mkdir -p /tmp/gemodelr-before-lib /tmp/gemodelr-after-lib
R CMD INSTALL --preclean --install-tests \
  --library=/tmp/gemodelr-before-lib /path/to/before-source-package.tar.gz
R CMD INSTALL --preclean --install-tests \
  --library=/tmp/gemodelr-after-lib /path/to/after-source

Rscript --vanilla benchmarks/benchmark_optimization.R \
  --library=/tmp/gemodelr-before-lib \
  --output-dir=/tmp/gemodelr-before-results --repetitions=5 --threads=1
Rscript --vanilla benchmarks/benchmark_optimization.R \
  --library=/tmp/gemodelr-after-lib \
  --output-dir=/tmp/gemodelr-after-results --repetitions=5 --threads=1

Rscript --vanilla benchmarks/benchmark_optimization.R \
  --library=/tmp/gemodelr-before-lib \
  --output-dir=/tmp/gemodelr-before-results \
  --case=schur-large --threads=4 --repetitions=5
Rscript --vanilla benchmarks/benchmark_optimization.R \
  --library=/tmp/gemodelr-after-lib \
  --output-dir=/tmp/gemodelr-after-results \
  --case=schur-large --threads=4 --repetitions=5
```

Run these sequentially on an otherwise idle host. The CSV records input sizes,
seed, threads, software/compiler versions, compiler flags, CPU, setup and warm-up time,
per-call median/range, peak RSS, R allocations, and oracle error. Per-repetition
timings, R profiles, allocation traces, and native Schur phase timers are saved
alongside the summary. Peak RSS includes setup and retained inputs, is available
through `/proc` on Linux, and is reported as missing elsewhere. `Rprofmem`
counts R allocations; native `std::vector` storage is reflected in RSS and
native scratch diagnostics instead. Profiling runs are separate from timing.

## Measured results (17 October 2026)

The before source is commit `901fcb0c070f802b6ca0e4e15604de5e0e0c39bd`.
Both builds used R 4.3.0, GCC 8.3.0 with the existing `-O2` flags,
Matrix 1.6-5, Rcpp 1.1.1.1.1, and ATLAS BLAS on the same 12-logical-CPU
Linux host. Matrix was installed into an isolated dependency library because
the host's default Matrix 1.6.3 is below the package's declared minimum.
Compilation, model loading, warm-up, oracle evaluation and profiling are
outside the execution timings below. Native cases also construct factors
outside timing. Public solves include their normal assembly, factorization
and update work and use the Matrix backend; native rows exercise the opt-in
C++ kernels directly.

The [result CSV](optimization-results-20261017.csv) includes exact sizes,
timing ranges, repetitions, memory, software/compiler information and native
binary fingerprints. The [per-repetition CSV](optimization-repetitions-20261017.csv)
retains every measured timing. All after measurements use the final compiled
implementation, including the S4 rooting repair. Short baseline controls were
confirmed again beside this final run; the unchanged five-repetition native
baselines were retained from the initial comparison. Values below are per-call
medians, in seconds.
Speedup is before divided by after.

| Workload | Before | After | Speedup |
| --- | ---: | ---: | ---: |
| Public solve, 8 equations | 0.00380 | 0.00390 | 0.97x |
| Public solve, 1,024 equations | 0.139 | 0.140 | 0.99x |
| Public solve, 8 equations, diagnostics | 0.433 | 0.299 | 1.45x |
| Public solve, 1,024 equations, diagnostics | 0.574 | 0.434 | 1.32x |
| Sparse LU, 512 rows, 1 RHS | 0.000600 | 0.000660 | 0.91x |
| Sparse LU, 512 rows, 64 RHS | 0.170 | 0.006 | 28.33x |
| Sparse LU, 513 rows, 64 RHS | 0.009 | 0.006 | 1.50x |
| Sparse LU, 2,469 rows, 64 RHS | 0.237 | 0.190 | 1.25x |
| Sparse LU, 2,469 rows, 256 RHS | 0.973 | 0.730 | 1.33x |
| Diagonal LU, 2,048 rows, 4,096 RHS | 0.534 | 0.036 | 14.83x |
| Small Schur batch, 1 thread | 0.000240 | 0.000240 | 1.00x |
| Large Schur batch, 1 thread | 14.440 | 0.463 | 31.19x |
| Large Schur batch, 4 threads | 2.806 | 0.141 | 19.90x |

Public cases, scalar LU, small Schur and the non-power-of-two LU panels use
seven repetitions; the other rows use five. Small public solves use ten calls
per repetition, scalar LU uses 100, and small Schur uses 50. The scalar-LU
regression is about 60 microseconds (10%). The shared kernel and stricter
storage validation add overhead; these timings do not separate their costs.
Public solves without diagnostics differ by less than 3%. No tolerance or
acceptance rule was loosened to obtain these results.

The 512-row results are particularly sensitive to the old column-major
workspace's access stride. The 513-row and 2,469-row cases give a more modest
view of the improvement on other layouts. These measurements establish
kernel improvements on generated workloads, not a full GTAP solve speedup.
All benchmark oracle errors were at most `4.45e-15` (limit `1e-10`).

Peak process RSS in the wide diagonal case fell from 409.41 MiB to
345.54 MiB, a reduction of 63.88 MiB (15.6%). Its solver workspace fell from
64 MiB to 0.5 MiB; retained inputs, result copies and R itself account for
the remaining RSS. Other cases differed by less than 2 MiB.
Large Schur's reported panel-plus-solve scratch fell from 512 KiB to 384 KiB
per active worker. R allocation byte totals are unchanged for these workloads;
the memory savings are in native workspace. RSS and allocation counts measure
different things and should not be added together.

### Profiling and measurement limits

The existing GTAP thread-scaling trace attributed about 96% of accumulated
native panel-worker time to triangular solves. Source inspection found RHS
updates striding across column-major storage inside each CSC coefficient
loop. In the synthetic large serial Schur case, its native triangular timer
fell from 14.406 to 0.432 seconds; multiplication fell from 0.0303 to 0.0258
seconds. These counters corroborate the locality change. A native `perf`
profile was unavailable because the host lacks its matching `perf_4.19`
helper; this report does not claim a sampled native stack profile.

Rprof attributed essentially all sampled time in the tiny diagnostic solve
to full garbage collections. The implementation keeps accurate full-GC
sampling and reuses phase samples. Diagnostic timings remain sensitive to
the live R heap and host load: an earlier matched seven-repetition run gave
0.429 to 0.379 seconds for the small case and 0.928 to 0.717 for the large
case. The table uses the final seven-repetition run consistently for public
cases. The initial small-public experiment also included method JIT
compilation; it was replaced
with three warm-ups on the same loaded linear model before measurement.

Neither full GTAP baseline timing nor the pending matched R/C++ release
qualification was repeated. Rebenchmark the optimized C++ backend with the
licensed GTAP workload before revising thread, panel or batch defaults.

## Changes evaluated

- Sparse triangular solves pack up to 32 RHS columns into a row-major tile.
  The coefficient update visits adjacent RHS values, preserves each column's
  arithmetic order, and bounds scratch storage to `n * min(nrhs, 32)` doubles.
  Serial and OpenMP execution share this kernel. OpenMP buffers are allocated
  before workers start and reused across regions.
- CSC pointer bounds and monotonicity are checked before indexing row/value
  slots. Schur positions are checked before subtracting one, avoiding signed
  overflow on missing integer values. Block elimination validates CSC and
  finite inputs, and uses wide indices for dense temporary blocks.
  Its reduced S4 matrix remains rooted while the enclosing return list is
  allocated, including under forced garbage collection. The shipped source
  mirror and required header are kept alongside one another in `inst/cpp`.
- Dense factors use tagged handles and exception-safe ownership transfer.
  Foreign pointers cannot be interpreted or deleted as factors. Numeric RHS
  coercion avoids cloning an already newly allocated integer conversion.
- Detailed R diagnostics reuse the four full-GC phase samples instead of
  collecting twice more for progress/final records. Heap byte estimates use
  R's reported MiB, correcting the previous treatment of node cells as
  eight-byte vector cells. The peak field now retains the largest phase sample.

The public facade, exported and registered signatures, backend IDs, defaults,
result structures and tolerances are preserved. No RNG calls, dependency
requirements or portable build flags were added or changed.
Diagnostic heap numbers deliberately change because their units and sampled
peak calculation are corrected. These heap estimates are distinct from RSS
and do not control the sparse memory budget.

## Verification

The package keeps the existing Rcpp `.Call` boundary: eleven registered
routines, with unchanged signatures and arities. `loadTablo()` parses legacy
and sparse specifications, `loadData()` builds the selected runtime, and
`solveModel()` dispatches through the existing backend adapters. Sparse solves
still require the full-system true residual before committing accepted state
and running postsimulation updates. Sparse Matrix factors, dense LAPACK
factors and the optional regional OpenMP loop retain their existing roles.
The legacy engine and backend/thread defaults are unchanged.

Completed on Linux:

- Source build/install with all seven HTML vignettes.
- Final full `R CMD check`, including tests, rebuilt vignettes and PDF manual:
  zero errors, zero warnings, two inherited notes (installed library size and
  the existing license placeholder). The [check log](optimization-check-20261017.txt)
  records every stage. The initial manual attempt could not locate its
  configured TeX command; selecting the existing executable with
  `R_PDFLATEXCMD=/home/zenz/.local/bin/pdflatex` resolved that environment issue.
  Source build also reports the existing version-3 RDS fixture's R >= 3.5.0
  requirement; that fixture and DESCRIPTION were not changed.
- Installed public API/numerical/portability contracts: 444 assertions passed
  in both before and after OpenMP builds; 473 passed in the after serial
  build, with one explicitly inapplicable OpenMP test skipped.
- Targeted native, boundary, residual, diagnostics and forced-GC tests:
  304 assertions passed in the after OpenMP build; 286 passed in the serial
  build with one OpenMP test skipped. Tile boundaries include zero RHS,
  31/32/33 and 63/64/65 columns, plus all four Matrix LU orderings.
- The same 304 focused assertions passed under UBSan, then under combined
  AddressSanitizer/UBSan, with halt-on-error enabled. LeakSanitizer was
  disabled because the host R and dependencies were not built for that check;
  no whole-process leak or race-detector claim is made.
- `-Wall -Wextra -Wpedantic` produced warnings in Rcpp headers and generated
  registration casts; none originated in the handwritten changed C++ code.
- The shipped source mirror compiled independently with its companion header
  and reconstructed the known solution to a deterministic elimination case.

Windows and macOS were not available for execution. The existing portable
Makevars files and serial fallback remain unchanged.

### Repository audits versus installed tests

The final complete built-package test run passed 2,121 assertions, with no
failures or test warnings. It skipped 161 repository-only audit tests, one
optional SuiteSparse capability test and the existing conditional serial-only
test, which is empty in this OpenMP run. Repository exclusions and conditional
test logic were not changed for this optimization; the serial contracts were
also run explicitly.

The source-tree suite was also run before editing and against the final
installed code. It is not green:

| Source-tree suite | Passed assertions | Failed assertions | Test errors | Skips | Warnings |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before | 2,787 | 29 | 23 | 1 | 5 |
| After | 3,026 | 42 | 23 | 2 | 5 |

The [failure comparison](optimization-test-delta-20261017.csv) records the
test cases on both sides. Existing failures include stale reviewed identity
counts, historical inventory expectations, an outdated attribution URL,
serialization source-evidence checks, and registry/cache assertions that
fail in the full source run but pass in fresh installed-core runs.
Those suite-order/state issues remain unresolved; the isolated core result
must not be read as a clean source-tree result.

The 13 additional failed assertions are audit bookkeeping: two require Git
lineage for the new, uncommitted mirrored header; two compare the new private
helper inventory against the existing ledger; and nine expect a blocked
release state where the changed inventory now correctly reports
`PROVENANCE_KEY_MISMATCH`. No new numerical or public-contract failing test
case was found. The additional skip is an empty, conditional serial-build
test in the full OpenMP source run; serial behavior was exercised separately.
The source mirror mismatch found in the first candidate run was repaired
before the final comparison.

Historical review hashes and attestations were left intact. The current
source inventory and release evidence need a separate review for these
changes, so this optimization does not establish release readiness or clear
the existing numerical qualification gate.

To repeat the focused and installed contract tests after `--install-tests`:

```sh
R_LIBS=/tmp/gemodelr-after-lib:/path/to/dependency-library \
  Rscript --vanilla -e 'testthat::test_package("GEModelR", filter="^(native-safety-and-tiling|diagnostics-sampling|elimination-gc|sparse-lu-cpp|sparse-schur-cpp|sparse-schur-openmp)$", stop_on_failure=TRUE)'

R_LIBS=/tmp/gemodelr-after-lib:/path/to/dependency-library \
  GEModelR_TEST_LIBRARY=/tmp/gemodelr-after-lib \
  GEModelR_EXPECT_MATRIX_VERSION=installed GEModelR_EXPECT_OPENMP=required \
  Rscript --vanilla tools/ci/run-installed-core-tests.R

R CMD build .
R CMD check GEModelR_0.1.0.tar.gz
```

For a serial build, supply a user Makevars containing
`SHLIB_OPENMP_CXXFLAGS =`, reinstall with `--preclean`, and change the core
runner's expectation to `GEModelR_EXPECT_OPENMP=forbidden`.
For sanitizer builds, use an isolated library and user Makevars setting the
applicable CXX flags and LDFLAGS to
`-fsanitize=address,undefined -fno-omit-frame-pointer -O1 -g`.
Preload the compiler's `libasan.so` into the R process and set
`ASAN_OPTIONS=detect_leaks=0:halt_on_error=1` and
`UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1` before running the focused
tests. The sanitizer coverage applies to this package, not uninstrumented
R, Matrix, Rcpp or BLAS binaries.

## Further review: 2026-10-17

This follow-up review identified nine further issues and opportunities. The
review itself applied no production fixes or prototype changes. Subsequent
implementation and validation are recorded below.
The [structured findings and measurements](deep-review-20261017.json) contain
source locations, repetitions, qualifications and a production source hash
manifest. All 45 production files compared byte-for-byte with the final
package archive checked above. Diagnostic scripts and raw results for this
review are in `/tmp/gemodelr-deep-review-20261017` on the review machine.

### Numerical correctness and test reliability

| Finding | Reproduction | Suggested repair |
| --- | --- | --- |
| R001: residual acceptance can fail open when the RHS norm overflows | With an identity matrix and four finite RHS entries of `1e308`, a candidate with true relative residual about `5e-5` is accepted at tolerance `2e-7`: the reported relative norm is zero. | Form the norm ratio using a common scale, avoiding an overflowing intermediate denominator. |
| R002: FGMRES norms overflow on finite input | The identity Schur operator with RHS `(1e200, -1e200)` fails after an unscaled sum of squares overflows. The Givens rotation code also uses unscaled squares. | Use scaled L2 norms and stable rotations, with large and tiny finite boundary tests. |
| R003: small shocks lose precision | The public linear `x=a` fixture returns zero for a shock of `1e-14`; at `1e-12`, relative error is about `0.08%`. | Stabilize compounding and remaining-shock formulas while preserving intended semantics and boundary behavior. |
| R004: source tests replace the package namespace mid-run | Four runtime groups pass 374 assertions with zero failures in a fresh process. Adding the baseline tooling's namespace reload produces 14 failed assertions and four errors. | Run source-based baseline proposal generation in a separate R process. |

R001–R003 reproduce in the untouched pre-optimization package. These are
finite-scale boundary cases; this review does not establish that ordinary
GTAP inputs trigger them. R004 explains several registry, cache and cleanup
failure families in the earlier full source run: tests retain references to
different generations of the package namespace. Historical source inventory
and attestation failures remain a separate review issue.

### Measured performance opportunities

Medians below use seven repeated batches, excluding compilation. The
isolated prototypes retain input/finite-value guards and use the existing
native kernel. They have not been integrated into the package.

| Finding and component | Current | Prototype | Speedup | Accuracy / cost |
| --- | ---: | ---: | ---: | --- |
| R006: prepare sparse factors once, 512 rows, one RHS | 0.660 ms | 0.220 ms | 3.00x | Maximum difference from the Matrix reference: zero. |
| R006: prepare sparse factors once, 2,469 rows, one RHS | 22.900 ms | 9.900 ms | 2.31x | Maximum difference from the Matrix reference: zero. |
| R007: reuse regional preconditioner results, eight regions of 128 variables and four global variables | 0.575 ms | 0.325 ms | 1.77x | Regional solves fall from 16 to eight; 34,608 additional retained bytes; maximum difference across 30 vectors: `5.56e-17`. |

Repeated factor validation alone takes about 60% of the larger single-RHS
call. A production implementation should provide solve-scoped prepared
factors with protected ownership, reusable scratch and tested invalidation.
It must retain initial validation and refactor when coefficient values
change. The preconditioner prototype retains the already computed regional
transfer matrices; its additional memory scales with regional sizes times
global width. Full solver convergence and lifecycle coverage remain
necessary. These are component speedups, with no new full GTAP timing or
end-to-end speedup claim.

### Memory estimates, object lifetime and cache reuse

- **R005:** preflight omits known dense Schur storage. A controlled
  770-equation synthetic partition passes a 2 MiB budget with a 0.41 MiB
  estimate, although one regional matrix needs 4.5 MiB and its matrix plus
  native factor need at least 9 MiB. The budget is documented as an estimate,
  not a hard RSS cap. The probe injects a validated synthetic partition using
  the existing native-backend test pattern. Estimates should account for
  backend-specific blocks, factors and worker scratch before allocation.
- **R008:** two successive solves of the same model each report an empty
  structural cache, despite retained metadata in committed state. Carry valid
  structural metadata into the next transaction, preserving existing pattern,
  closure and batching checks; numeric factors still require refactorization.
- **R009:** `emitted$A` retains the assembled matrix during updates after the
  explicit matrix variable is cleared. Release this additional reference once
  acceptance is complete. Disabled diagnostics also warrant a review of
  accumulated histories; their full-model memory cost was not measured here.

These three reproductions also agree with the pre-optimization build.

### Additional native validation and repair order

Two hundred deterministic randomized elimination/reconstruction cases,
including independent row/column permutations and zero retained variables,
matched independent Matrix solves. Maximum absolute difference was
`1.67e-16`; maximum normalized infinity residual was `4.91e-16`. The same
cases passed with AddressSanitizer and UBSan, with no reported sanitizer
errors. LeakSanitizer was disabled. These checks cover this native path in
the recorded Linux environment and do not establish absence of all defects.

Recommended order: repair residual acceptance and test-process isolation;
stabilize FGMRES and shock arithmetic; then integrate prepared sparse factors
and regional solve reuse with regression coverage. Follow with the memory
estimate, matrix-lifetime and cross-solve structural-cache repairs, and use
the existing shock workload to measure their combined effect.


## Repairs implemented (17 October 2026)

The baseline for these repairs is the captured working tree, including
its earlier uncommitted optimizations, at HEAD
`901fcb0c070f802b6ca0e4e15604de5e0e0c39bd`. A fresh isolated build reproduced
the findings before editing. The untouched pre-optimization package also
reproduced the numerical, memory and cache defects. Existing unrelated edits
remain unstaged; repair commits contain the new changes and their tests.

### Changes and compatibility

| Finding | Implemented change | Regression coverage |
| --- | --- | --- |
| R001 | Form residual norm ratios on a common scale; preserve `max(1, ||rhs||)` semantics and reject invalid arithmetic before acceptance. A nonzero residual cannot underflow to an exact zero ratio. | `test-scaled-residuals.R`: overflowed RHS norm, ordinary/extreme/zero RHS, non-finite inputs and zero tolerance. |
| R002 | Use scaled L2 norms, normalize large RHS vectors before Arnoldi, use stable rotations, and verify the returned unscaled solution before reporting convergence. Full Schur checks and tolerance mapping use scaled arithmetic too. | `test-scaled-numerics.R`: finite identity systems through `1e308`, tiny RHS, large operators and full-system convergence. |
| R003 | Use stable compounding and remaining-shock formulas in both engines. Preserve tiny nonzero RHS through native elimination/reconstruction; pivot rejection is relative to the block's original coefficient scale. | Tiny positive/negative shocks, substeps, values immediately above -100%, exact -100% boundaries, and matrices scaled from `1e-200` to `1e200`. |
| R004 | Evaluate source baseline proposals in a clean Rscript process, with an explicit tool path and no inherited `R_TESTS` startup hook. Installed benchmark tests copy the installed package into an isolated library instead of rebuilding it as source. | Namespace/registry/runtime identity checks, an unrelated outer script, inherited startup hooks, standalone installed benchmark execution, and a second full-suite file order. |
| R005 | Add regional/global dense matrices, factors, simultaneous copies, transfers, Arnoldi vectors and native scratch to the budget estimate. Native scratch follows the bounded kernel buffers; sparse factor fill remains an estimate from sparse capacity. | The original 770-equation synthetic reproducer now rejects a 2 MiB budget; large original local groups retain linear scratch accounting. |
| R006 | Prepare validated sparse-factor snapshots once, protect their R storage, and reuse native scratch. Tagged handles reject foreign, released and deserialized pointers; cleanup releases them explicitly. Preflight verifies the prepare/solve/release protocol. | All four Matrix LU orderings, repeated RHS and panel widths, original-factor mutation, GC, malformed factors, released/foreign/serialized handles and partial native installations. |
| R007 | Retain regional transfer matrices already computed during construction and reuse first-pass regional solutions. | Reference preconditioner equivalence, regional solve counts, coefficient updates, fresh versus cached builds and changed ordering/batching. |
| R008 | Carry only structural metadata into the next transaction. Keys check index layout, pattern, grouping and batching; every build refactors current numeric coefficients. | Consecutive public solves, serialization/closure invalidation, value changes, pattern changes and all LU orderings. |
| R009 | Clear `emitted$A` after acceptance. Disabled diagnostics retain only the latest solver record and discard its unused solution vector; requested detailed reference diagnostics retain their existing solution field. | Update-hook matrix lifetime and diagnostic-structure compatibility checks. |

No public method signatures, backend defaults, RNG behavior or registered
native routine arities changed. No dependencies or compiler flags were added.
Tiny-shock preservation, scale-relative pivots and rejection of falsely
accepted residuals are intentional numerical corrections. The percentage
formulas retain compounding semantics, including rates below -100%; they do
not substitute logarithmic formulas with a narrower domain.

Prepared factors own immutable snapshots of their input factors. Changing a
model's coefficients creates new numeric factors and regional transfers;
structural cache entries contain no factors, external pointers or solutions.
A snapshot copy costs setup time and transient memory. Retained transfer
storage scales with regional size times global width. Budget estimates are
planning guards, not a hard RSS limit or a proven bound on sparse LU fill.

### Repeat the component measurements

Use separate before/after installations with `--install-tests` and identical
R, Matrix, Rcpp, compiler, BLAS and thread settings. The script uses seed
171017, seven measured batches and three warm-ups. Matrix factorization and
prepared-handle construction are outside the repeated solve timing; handle
setup time is reported separately. R allocation profiling is also outside
timing. Process peak RSS includes setup, retained oracle inputs and the R
heap, and is available on Linux. The component harness deliberately retains
the original Matrix factor alongside its prepared snapshot for comparison;
its RSS is not the steady-state footprint of a production model solve.

```sh
REPAIR_LIBRARY=/tmp/before-lib REPAIR_DEPENDENCIES=/path/to/deps \
  REPAIR_OUTPUT=/tmp/before-components.csv \
  Rscript --vanilla benchmarks/benchmark_repairs.R
REPAIR_LIBRARY=/tmp/after-lib REPAIR_DEPENDENCIES=/path/to/deps \
  REPAIR_OUTPUT=/tmp/after-components.csv \
  Rscript --vanilla benchmarks/benchmark_repairs.R

R_LIBS=/tmp/after-lib:/path/to/deps Rscript --vanilla -e \
  'testthat::test_package("GEModelR", filter="^(scaled-.*|prepared-.*|regional-reuse|memory-cache-lifecycle|randomized-native-reuse)$")'

R CMD build .
R CMD check GEModelR_0.1.0.tar.gz
```

The randomized native group repeats 200 cases using seed 171018, independent
row/column permutations, zero retained variables, scales `1e-150`, `1` and
`1e150`, all four LU orderings and multiple RHS values per prepared factor.
Comparisons use independent Matrix solves and the full-system scaled
residual, at tolerance `1e-12`.

### Results and verification

The [validation record](repair-validation-20261017.json) and
[package-check log](repair-check-20261017.txt) bind the checks to source hashes.
The [component repetitions](repair-components-20261017.csv) record the final
seven-batch comparison on R 4.3.0, Matrix 1.6-5, Rcpp 1.1.1.1.1, GCC 8.3.0
with the existing `-O2` build, and ATLAS BLAS on this Linux x86_64 host. Times
below are medians; brackets give the observed range. Each process used one
native thread. Other verification and full-model jobs shared the host.

| Component | Before | Integrated reuse | Speedup |
| --- | ---: | ---: | ---: |
| Sparse LU, 512 rows, one RHS | 0.670 ms [0.660, 0.920] | 0.270 ms [0.260, 0.300] | 2.48x |
| Sparse LU, 2,469 rows, one RHS | 26.800 ms [25.400, 34.800] | 10.500 ms [10.400, 11.500] | 2.55x |
| Regional preconditioner, eight 128-row regions, four global variables | 0.650 ms [0.625, 0.825] | 0.375 ms [0.375, 0.425] | 1.73x |

The sparse factors have 161,837 and 5,650,785 stored L/U entries respectively.
Their one-time prepared-snapshot setup took 0.002 and 0.234 seconds, outside
solve timing: the larger setup amortizes after about 15 repeated vector
solves in this measurement. Sparse-solve oracle differences were zero.
Regional reuse reduced 16 regional solves to eight, retained 34,608 transfer
bytes and differed from the prior application by at most `5.56e-17`.
Per-application R allocation fell from 154,824 to 91,144 bytes (41.1%).
Sparse-solve R allocation totals were unchanged. Process peak RSS after the
larger LU case was 368.77 MiB before and 371.77 MiB after; it includes the
original factor retained for the oracle and is not isolated native scratch.
These measurements establish component gains, not equivalent whole-model
speedups or universal memory reductions.

The [public workflow summaries](repair-public-20261017.csv) contain seven
repetitions for each existing small/large case, with diagnostics disabled or
enabled. An initial large, non-diagnostic comparison was 0.154 to 0.190
seconds, a 23% slowdown. It did not repeat consistently in interleaved fresh
processes with 15 repetitions each: before medians were 0.147 and 0.148
seconds; after medians were 0.156 and 0.146 seconds, with overlapping ranges.
The [60 control repetitions](repair-public-controls-20261017.csv) span
0.140–0.190 seconds before and 0.144–0.228 seconds after.
Profiles remained dominated by existing label parsing and updates. This
shared-host experiment establishes neither a consistent regression nor a
public Matrix-workflow speedup. Compilation and setup remain excluded.

Completed verification includes:

- 3,308 installed assertions passing in both ordinary and deterministic
  random file order, with zero failures or test warnings. The 165 skips
  concern repository-only audits, the optional SuiteSparse capability and an
  empty conditional serial test. Source-only producer audits still run from
  actual sources; installed scripts execute in their own library/processes.
- 1,482 focused assertions passing under combined ASan/UBSan, including the
  200-case scaled elimination/reconstruction and repeated-RHS comparison.
  The final handwritten native sources match the instrumented sources.
  LeakSanitizer was disabled; R and dependency libraries were not rebuilt
  with sanitizers. No whole-process leak or race-detector claim is made.
- 1,547 focused assertions passing in the serial build, including public
  rejection of unsupported thread counts. All four LU orderings are covered.
- `-Wall -Wextra -Wpedantic` syntax diagnostics on the prepared native
  boundary: zero diagnostics from handwritten code; Rcpp header warnings
  remain in the saved diagnostic log.
- Complete source suite: 4,334 passing assertions across all 44 test files,
  26 failed assertions and
  19 errors, versus 3,026 / 42 / 23 at this task's baseline. No newly failing
  test case was found, and no existing case gained failed assertions or a new
  error. Registry/cache/cleanup failures were repaired. The
  remaining cases are inherited identity/provenance/release-evidence audits,
  including frozen source counts and historical inventory assumptions. Their
  assertions and accepted records were preserved; this is not a claim that
  the repository source/release gate is green.

The final full `R CMD check`, including tests, rebuilt vignettes and the PDF
manual, completed with zero errors, zero warnings and two inherited notes
(installed library size and the existing license placeholder). The source
build also retains the existing version-3 serialization fixture notice for
R >= 3.5.0. The [source test comparison](repair-source-test-delta-20261017.csv)
records the inherited audit failures and the resolved runtime cases.
Windows and macOS were unavailable for execution. Portable Makevars and the
serial fallback remain unchanged.

Repeat the installed test orders with the committed runner:

```sh
REPAIR_LIBRARY=/tmp/after-lib REPAIR_DEPENDENCIES=/path/to/deps \
  Rscript --vanilla benchmarks/check_repair_tests.R
REPAIR_LIBRARY=/tmp/after-lib REPAIR_DEPENDENCIES=/path/to/deps \
  REPAIR_ORDER_SEED=171023 Rscript --vanilla benchmarks/check_repair_tests.R
```

This changes file order while retaining helper declarations before their
uses. `testthat`'s expression-level `shuffle=TRUE` also shuffles top-level
helper definitions and is unsuitable for the current test-file layout.

### Full GTAP comparison

Three interleaved before/after C++ pairs completed successfully against
the same local GTAP 12a inputs and nonzero productivity shock. Each fresh
process used `iter=1`, `steps=1`, postsimulation and detailed diagnostics,
four threads, panel size 64 and region batch size 16, with no additional
warm-up. The workload has 26,781,398 simulation equations, a 389,253-row
reduced system and 124,378 retained external unknowns. Both builds used 18
reduced iterations in every run. This compares two C++ builds; trusted
Matrix/reference comparisons use the generated workloads above.

The [six measured runs](repair-gtap-20261017.csv) and
[three complete solution/output comparisons](repair-gtap-agreement-20261017.csv)
contain aggregate evidence only. Values below are medians with observed
ranges; process wall time includes input/setup and saving the solution RDS.

| Metric | Before | Integrated repairs |
| --- | ---: | ---: |
| Public solve, including postsimulation (s) | 691.888 [633.172, 757.403] | 637.278 [632.132, 706.501] |
| Process wall time (s) | 766.204 [694.663, 818.002] | 694.506 [682.572, 760.151] |
| Peak process RSS (GiB) | 14.599 [14.599, 14.693] | 15.511 [15.509, 15.519] |

Median solve time was 7.9% lower. The first two pairs were 6.72% and 8.64%
faster; the third was 0.65% slower. Peak RSS increased by 6.2% at the median.
Prepared snapshots and retained transfers add storage, but this experiment
does not isolate their contribution to the RSS change. The first run was
slowest for both builds on the shared host. Fixed interleaving, three pairs,
host contention and cache effects limit causal precision; these observations
are not a guaranteed GTAP-wide speedup or a peak-memory improvement.

All solution attributes and selected-output structures matched. Maximum
absolute differences across all three complete solution vectors and compact
outputs were `9.95e-14` and `9.95e-14` respectively. Every value was
finite; full relative residuals were at most
`6.247e-09` before and
`6.267e-09` after, below `2e-7`.

The immutable after benchmark snapshot has the same handwritten native
sources as the final code. Later R refinements cover boundary arithmetic,
preflight validation, budget scratch accounting and requested reference
history fields; those refinements have focused regression coverage. Licensed
inputs and full solution artifacts remain outside source control in
`/tmp/gemodelr-repairs-20261017/gtap`. Only aggregate metrics and input
fingerprints are committed.

To repeat this comparison, set the library, dependency and licensed input
paths below. Run from the repository root and keep the output directory
private, because the RDS files contain complete model solutions. Each
library must be an immutable installation made from its recorded source
snapshot; the launch process's Git HEAD is not the library's source identity.

```sh
mkdir -p "$REPAIR_GTAP_OUTPUT"
for repetition in 1 2 3; do
  for build in before after; do
    case "$build" in
      before) library="$REPAIR_BEFORE_LIBRARY" ;;
      after) library="$REPAIR_AFTER_LIBRARY" ;;
    esac
    R_LIBS="$library:$REPAIR_DEPENDENCIES" \
      OMP_NUM_THREADS=4 OPENBLAS_NUM_THREADS=1 \
      Rscript --vanilla benchmarks/benchmark_gtap12a_run.R \
      --data-dir="$REPAIR_DATA_DIR" --tablo="$REPAIR_TABLO" \
      --closure-file="$REPAIR_CLOSURE" --shocks-file="$REPAIR_SHOCKS" \
      --backend=StructuredSchurFGMRESCpp --threads=4 --iter=1 --steps=1 \
      --postsim=true --diagnostics=true --warmup=false \
      --panel-size=64 --region-batch-size=16 --repetition="$repetition" \
      --run-id="$build-$repetition" \
      --output="$REPAIR_GTAP_OUTPUT/$build-$repetition.csv" \
      --solution-output="$REPAIR_GTAP_OUTPUT/$build-$repetition.rds"
  done
done
Rscript --vanilla benchmarks/compare_repair_gtap.R \
  "$REPAIR_GTAP_OUTPUT" /tmp/gtap-agreement.csv 3
```

The comparator verifies CSV/artifact identity, workload/runtime settings,
types, attributes, output structure and finiteness before reporting maximum
absolute differences. Its synthetic checks cover changed values, non-finite
solutions, mismatched attributes/output shapes and stale artifact metadata.
