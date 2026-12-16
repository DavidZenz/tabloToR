# GTAP implementation audit

16 December 2026 · Linux x86-64 · R 4.3.0 · Matrix 1.6-5

## Decision

Use the revised implementation for local scenario work. The validated
source revision is `80c8be54174f529d62b4527495ee8eeb7eb4a72a`.
The main outstanding issues are the input CIF imbalance, the cost of the
largest model, and the repository's existing release-review failures.
No GEMPACK result was available as an independent economic benchmark.

This audit compared the development baseline `830c2be`, the first integrated
GTAP version `4b3ae7a`, and the revised code. The scripts in `benchmarks/`
and the report are development files excluded from the package build.
The source archive `GEModelR_0.1.0.tar.gz` checked here has SHA-256
`6612303d05c3b9a1c99947ebea73a2827e56f221ee1dc4913ad1a54e8344ffa1`.

## What changed

| Problem found | Correction and regression coverage |
| --- | --- |
| Different spellings of a shock could bypass cancellation or block the wrong swap. Direct arrays with a different member order could hit the wrong cell. | Resolve labels to coordinates before summing and checking roles. Align direct inputs by set member, preserve positional inputs and reject malformed nonzero values. |
| Resetting the closure could leave a retired direct shock in legacy inference. | Clear retired inputs while retaining unaffected shocks and updated levels. Both engines now repeat the reset after saving and reopening. |
| Checkpoints could record an earlier legacy shock or reject untouched sparse exogenous cells. | Save the live input for the next solve. Validate all restored coordinates and distinguish missing storage from malformed state. |
| A flat or reordered database header could be returned in model order. Arithmetic on mismatched axes could give misleading balances. | Reverse READ alignment, preserve header metadata and validate each account's axes. Tests include asymmetric flows, factors, taxes and transport margins. |
| Splitting a global Schur block across panels could apply the correction to the wrong columns. Swaps between local blocks could invalidate the partition. | Correct only the columns in the current panel. Keep unmatched coordinates with their equations and move surviving cross-block pairs into the global system. |
| A small scaled residual could hide larger discrepancies in reconstructed flows. | Aim for `1e-12` in default Schur iterations, scale the reduced tolerance to the original right-hand side and preserve the full-system acceptance limit of `2e-7`. Explicit tolerance settings remain available. |
| Memory estimates and OpenMP diagnostics could disagree with the actual solver path. | Share partition accounting between `estimateMemory()` and solve preflight. Respect the OpenMP thread limit and report the team used. |
| Applying many shocks copied a variable array repeatedly. | Update each affected variable once. The 3,072-shock check reduced profiled allocations above 2 KiB from 436,026,416 to 939,752 bytes. These figures measure just shock application. |

## Validation results

| Check | Result |
| --- | --- |
| Built source archive, including PDF manual and ten vignettes | 4,344 passes, 125 skips, no warnings or errors. One note on installed size (9.6 MB, including 8.1 MB of native libraries). |
| Unbuilt development directory | 4,363 passes, 202 skips and zero test failures. Both warnings concern the absence of prebuilt vignettes under `inst/doc`. Four notes cover development files, long paths, installed size and source metadata. |
| Installed tests in a seeded file order | The same 4,344 passes and 125 skips, with zero warnings or failures. Seed 20261216. |
| Installed core, forced serial and OpenMP | 483 and 454 assertions passed. A serial-only build exercised the fallback. Separate runs covered dynamic teams, a one-thread limit, and one and four requested runtime threads. |
| Instrumented native code | 1,787 assertions passed under AddressSanitizer and UndefinedBehaviorSanitizer with no skips or warnings. Leak detection was disabled. The host R, dependency libraries and BLAS were uninstrumented. |
| Independent dense oracle | All 1,600 solves passed. The worst absolute error was `1.03e-10` or less. Four modes covered legacy, scalar sparse, vectorized sparse and cached sparse assembly. |
| Ordinary and percentage changes | 32 combinations of engine and step counts matched analytical solutions within `1.60e-13`. |
| GTAP v7, June 2017 and August 2023 | 349 assertions passed per model, with the optional input enabled. Another 108 solves per model covered three sizes, nine closure cases and four backends. Maximum absolute difference from Matrix was below `1.63e-10`. |
| Small GTAP legacy comparison | Both models passed homogeneity, tariff, quota and mixed-swap cases. Worst complete-solution difference from sparse Matrix was below `3.71e-12`. Checkpoint restores, result arrays and reloaded databases were also compared. |
| Database exports | All 32 updated READ headers round-tripped across seven layouts on each model. Four combinations of swapped/standard and compact/full checkpoints passed per model. |
| Documentation and installation | Clean installation, smoke test, source archive scan (214 entries), site scan (64 entries), help links and Matrix metadata passed. Regeneration left help and exports unchanged. |

A three-region synthetic quota target of −5% produced a tariff increase
of 2.058515 percentage points using both root finding and an indexed closure
swap. This is a fixture result.

### Scale and economic checks

The reference accounting helper and the package agreed on maximum
absolute discrepancies to within `1.87e-9` across balanced, updated,
aggregated and full input data. The package checks each transport mode
separately. For that comparison the per-mode totals were also calculated
from raw flows and reconciled with the reference's combined total.

The 163-region, 65-commodity input passed six of seven checks. Directly
subtracting FOB values and freight from CIF values confirmed 7,178 of
1,726,985 cells outside the default tolerance. The largest discrepancy
was about 0.25929 against a limit of 0.04693. Review the input before
interpreting scenarios. No data or tolerance was modified to clear it.

| System | Exercise | Maximum absolute difference |
| --- | --- | ---: |
| 215,946 equations, 3 regions and 65 goods | Numeraire, tariff removal, tariff increase and quota. Direct structured solve versus R and native-assisted FGMRES | 4.40e-8 |
| 414,658 equations, 25 regions and 22 goods | Balanced synthetic case with numeraire, tariff and cross-block swaps | 3.54e-9 |
| 980,721 equations, 12 regions and 65 goods | Tariff and quota, direct versus native-assisted structured solves | 1.35e-9 |
| 2,782,321 equations, 28 regions and 65 goods | 44 bilateral tariff changes and one quota. Direct structured solve versus native-assisted FGMRES | 8.77e-10 |

In the largest completed run the selected outputs matched within `6.72e-10`.
The exported databases differed by at most `1.50e-8` in absolute terms and
`1.33e-16` in relative Euclidean norm. Both solves met the −1% quantity
target. The direct solve took 197 seconds with 2.18 GiB of peak process
RSS. The iterative run took 311 seconds with 6.06 GiB at two workers.
These single observations inform backend selection for this case only.

The 65-good aggregations sum monetary flows on each region axis and use
simple averages for regional parameters. They provide stress tests and
retain an input discrepancy. Economic interpretation requires a calibrated
aggregation. In the 215,946-equation numeraire run, tightening the default
iteration target reduced the largest discrepancy against the direct solve
from about 0.01274 to below `4.40e-8`.

The full current model has 40,508,746 unknowns. A 32 GiB budget blocked
the direct structured solve at 48.60 GiB and the two iterative variants
at 161.68 and 162.75 GiB, without assembly or changes to accepted levels.
The generic Matrix estimate of 24.46 GiB does not reliably predict sparse
LU fill at this scale. No full-size factorization was attempted. The
older 26,781,398-equation run in [the optimization notes](OPTIMIZATION.md)
used a different equation boundary and cannot validate the expanded system.

### Independent column and solver comparison

For the 45,811-equation synthetic system, manually substituting columns
from whole-variable closure runs reproduced the labelled matrix and
right-hand side of the indexed API exactly in all five cases. These were
a standard tariff shock, a bilateral technology swap, a quota, a regional
swap and a mixed three-coordinate swap. The first two reused saved
matrices from the original comparison. The quota right-hand side was
computed directly from the released quantity column and its target.

The external PIE linear solver and three GEModelR backends agreed on these
systems within `1.21e-10`. This isolates the linear algebra. Both sides
used GEModelR-generated coefficients. For the regional swap a 5% tariff
power shock pushed four updated investment flows below zero. All three
backends warned. Repeating at 0.1% with warnings treated as errors
passed and matched the external linear solution within `3.14e-11`.
Treat an out-of-bounds update as a reason to reassess the scenario even
if the linear residual passes.

## Development-suite comparison

| Clean checkout | Passes | Failed assertions | Errors | Warnings | Skips |
| --- | ---: | ---: | ---: | ---: | ---: |
| `830c2be` | 5,108 | 36 | 21 | 3 | 2 |
| `4b3ae7a` | 5,459 | 38 | 21 | 3 | 4 |
| `80c8be5` | 5,664 | 28 | 20 | 3 | 5 |

The 26 test cases with failures, errors or warnings on the revised source
also had issues in both earlier runs. Four other test cases now pass.
The checkout runs include development-only evidence and release tests.
They omit the optional external GTAP file. The focused runs above supply it.

- Seventeen errors concern the reviewed identity map. The original source
  already failed its fingerprint. The reviewed mixed-case count of 423
  is now 433. Two occurrences came from the integrated native changes,
  six from the first implementation and two from this audit.
- Two errors concern historic predecessor references. The current scan
  found zero active predecessor references. The exact historical record
  still differs. One further error concerns serialization review hashes.
- The failed assertions cover the provenance inventory and release gates.
  Three warnings come from subprocesses testing invalid combinations of
  command-line arguments. No historical review or approval was reset.
- The source-selection policy omitted six tracked development benchmarks
  at `80c8be5`. Local staging reproduced `SOURCE_POLICY_INCOMPLETE`.
  The follow-up lists them, this report and the backend comparison script
  as excluded development material. The package source files are unchanged.

## Performance decisions

The [reproduction commands](GTAP-SCENARIOS.md) time individual operations
on a shared host. The component timings below exclude parsing, data loading and model updates.
Each configuration used a fresh process, one warm-up and three timed calls.

| Regions × goods | LU 3 → 2 median seconds | Peak RSS ratio | Assembly, cache off → on, seconds |
| --- | ---: | ---: | ---: |
| 16 × 6 | 3.758 → 0.137 | 0.862 | 0.638 → 0.428 |
| 19 × 5 | 6.275 → 0.263 | 0.791 | 0.673 → 0.464 |
| 23 × 4 | 13.677 → 0.233 | 0.745 | 0.630 → 0.528 |

- **Keep automatic LU order 2 limited to the tested eligibility rules.**
  All three shapes exceeded the 20% time target, stayed below the 1.10
  memory ratio ceiling and matched order 3 within `6.04e-13`. The installed
  model API selected order 2 on all three.
- **Keep position caching opt-in.** Matrix structure, values and right-hand
  sides matched exactly. The 23 × 4 result improved by only 16.2% on this
  revision. A separate set of three earlier trials also missed the target
  once on this shape.
- **Keep backend choice explicit.** In the swapped 23 × 4 case, the direct
  structured path differed from Matrix order 1 by `1.51e-13`. Time improved
  by 25.7% in this run and only 14.9% in an earlier run.
- The paired benchmark reader rejected 14 malformed inputs, including
  mismatched identities, wrong mode labels, nonfinite solutions and
  inconsistent timings.

## Remaining work in priority order

1. **Validate the source accounts.** Investigate the CIF discrepancies and
   compare a calibrated case with an independently produced solution. The
   1,215 positive EU-to-UK flows checked in the first 45 commodities all had
   zero initial tariff, so removing those duties alone is a zero-shock test.
2. **Measure full-scale memory safely.** Record the sizes of surviving blocks
   after elimination. Use those measurements to refine the preflight model
   while retaining a conservative bound before allocation. Include sparse
   factor fill and the cost of reconstruction.
3. **Review the development evidence before publication.**
   The recorded inventory has 347 entries against 440 in the revised source.
   It differs by 99 additions, 131 changed expression hashes and six removals.
   The original development baseline already differed by 70 additions,
   83 changes and five removals. Review the identity mapping, source hashes,
   serialization review and provenance ledger through their normal process.
   Historical approvals and fingerprints were left intact.
4. **Repeat on supported platforms.** This run covered Linux and the Matrix
   floor. Windows, macOS and the newer Matrix version remain untested here.
   Profile cache invalidation and diagnostic overhead separately before
   changing any performance default.

## Reproduce the targeted tests

From the development root with the revision under test installed, run the
following. The dense test is self-contained. The backend comparison needs
a matching local GTAP v7 TABLO file. It generates its data in memory.

```sh
Rscript --vanilla benchmarks/validate_closure_swaps.R 400
export GEMODELR_GTAP_V7_TAB="/path/to/gtapv7.tab"
export OMP_NUM_THREADS=2 OPENBLAS_NUM_THREADS=1
Rscript --vanilla benchmarks/validate_gtap_backends.R 2
Rscript --vanilla -e 'testthat::test_local(filter = "closure-swaps|^gtap$|sparse-scenarios")'
```

Run the backend comparison once per local TABLO version. Use one worker
for a serial build. Private models, HAR data, reference scripts and saved
solutions are excluded from the repository.
