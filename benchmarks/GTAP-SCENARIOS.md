# GTAP scenario validation

See the [implementation audit](GTAP-AUDIT.md) for the revised solver,
additional model sizes, corrected memory estimates and current test results.
The measurements on this page describe the initial implementation.

The development package at `36a9742` was tested on Linux with R 4.3.0
and Matrix 1.6-5. The comparison used an external GTAP v7 TABLO file
and the balanced synthetic data from `tests/testthat/helper-gtap.R`.
The code in the package was implemented independently. Neither the
external scripts nor the model or licensed inputs are distributed here.

## Reproduce the comparisons

From the repository root, set `GEMODELR_GTAP_V7_TAB` to your local model.
Run with `pkgload` and the package dependencies installed. Use a private
output directory. Linux supplies the peak resident memory measurement.

```sh
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
results=$(mktemp -d)
for mode in lu0 lu1 lu2 lu3 structured
do
  Rscript --vanilla benchmarks/benchmark_gtap_operations.R 3 4 "$mode" "$results"
done
for mode in lu3 lu2 uncached cached
do
  Rscript --vanilla benchmarks/benchmark_gtap_operations.R 16 6 "$mode" "$results"
  Rscript --vanilla benchmarks/benchmark_gtap_operations.R 19 5 "$mode" "$results"
  Rscript --vanilla benchmarks/benchmark_gtap_operations.R 23 4 "$mode" "$results"
done
for mode in lu1-swap structured-swap
do
  Rscript --vanilla benchmarks/benchmark_gtap_operations.R 23 4 "$mode" "$results"
done
Rscript --vanilla benchmarks/check_gtap_operations.R "$results" lu2
```

The current gate adds a 19 × 5 holdout to the two original sizes and
rejects incomplete or mislabeled runs. It compares emitted systems,
column order, input and implementation
fingerprints, versions and thread settings. The final argument selects the performance gate.
Choose `lu2` (default), `cached`, `structured-swap` or `all`. All seven
comparisons must be present. Every run checks correctness across all
candidates. Each selected comparison must also reduce median time by at
least 20% without increasing peak RSS by more than 10%. Test each TABLO
edition in a separate directory. Each measurement uses a fresh
process per configuration, one warm-up and three timed calls. Times exclude
parsing, model loading and updates. LU and structured times include linear
reduction, solve and reconstruction. Assembly times include matrix and
right-hand-side equality checks. Peak RSS covers the whole process.
The shared host was also running validation jobs.

| Regions × goods | Operation | Median seconds, base → candidate | Peak KiB, base → candidate | Max absolute difference |
| --- | --- | --- | --- | --- |
| 16 × 6 | Matrix order 3 → 2 | 3.181 → 0.130 | 473672 → 401408 | 3.57e-13 |
| 23 × 4 | Matrix order 3 → 2 | 7.914 → 0.176 | 545944 → 415960 | 5.12e-13 |
| 16 × 6 | Repeated assembly, cache off → on | 0.407 → 0.316 | 407060 → 409416 | 0 |
| 23 × 4 | Repeated assembly, cache off → on | 0.547 → 0.374 | 395940 → 424192 | 0 |
| 23 × 4 | One bilateral swap, Matrix order 1 → StructuredSchur | 0.516 → 0.363 | 422432 → 405236 | 1.51e-13 |

- Automatic Matrix selection requires at least 20% lower median linear time,
  a peak RSS ratio at most 1.10, relative residual at most 2e-7 and maximum
  absolute solution difference at most 1e-6. Order 2 passed both medium
  fixtures. The maximum measured relative residual across these paired
  LU runs was 1.53e-14. The installed model API also selected order 2 on
  both fixtures and reproduced these solution differences. Automatic
  eligibility and the user override are in the backend guide.
- The small 3 × 4 control had median times of 0.013, 0.007, 0.005 and
  0.005 seconds for orders 0 through 3. The default stays at 3 for small
  systems. Natural ordering was excluded from larger trials due to fill risk.
- The position cache remains opt-in. The final paired run improved both
  assembly medians, but an earlier 23 × 4 trial took 0.497 seconds cached
  versus 0.467 uncached. A gain of at least 20% was not repeatable across
  trials. The installed multi-step test with a bilateral swap produced
  identical solutions, selected outputs and updated databases with the
  cache on and off.
- The swapped comparison checks reconstruction against a separate solver.
  It cannot isolate the effect of partial matching. An additional synthetic
  cross-block test checks promotion of one coordinate and its equation,
  reconstruction and a rejection under a small fill budget. No automatic
  backend change is made.

These are component comparisons. They do not measure an end-to-end speedup
or establish agreement with GEMPACK.

## Data-free closure check

Run `Rscript --vanilla benchmarks/validate_closure_swaps.R` to compare
120 seeded batches of scalar, regional and bilateral swaps against an
independent dense solve. The script exercises both engines, two sparse
assembly paths, position caching and restarts. Pass a positive trial
count as the only argument for a longer run.

## Economic and integration checks

With the revised package installed and `GEMODELR_GTAP_V7_TAB` set, run
`Rscript --vanilla benchmarks/validate_gtap_backends.R 2` for 108 solves
across four backends on synthetic flows. Use `1` for a serial build.
To run the corresponding package tests from source, use the following command.

```sh
Rscript --vanilla -e 'testthat::test_local(filter = "closure-swaps|^gtap$|sparse-scenarios")'
```

The external-model tests skip when the TABLO path is absent. With the
model available they exercise zero shock, price homogeneity, real GDP,
tariff incidence, Walras slack, updated input reload and individual and mixed closure
swaps on Matrix, StructuredSchur and StructuredSchurFGMRES. The cross-block
cases include StructuredSchurFGMRESCpp and a compact checkpoint restore. The three
guides were executed with the small synthetic economy. The quota target
of −5% gave a 2.058515 percentage-point increase from a zero tariff.
Solving directly for the tariff power gave the same numerical value.

For a separate licensed database, run the installed build with `HARr`
available. Supply paths to a matching model and directory containing
`sets.har`, `basedata.har` and `default.prm`, followed by a memory budget
in GiB. Keep console output private.

```sh
Rscript --vanilla benchmarks/validate_gtap_scenarios.R "$tab" "$data" 32 StructuredSchurFGMRES
```

The 163-region, 65-commodity GTAP 12a input loaded successfully. Six
of seven initial identities passed. The CIF discrepancy was independently
confirmed from the original HAR values. The structured solver estimated
160.77 GiB for 40,508,746 equations. The 32 GiB budget on a 62 GiB host
stopped the run before emission. Full-scale solves remain unverified.

## Compare installed versions on Linux

Run from the development checkout with Python 3, taskset, Rscript and two
separately installed builds. Use a trusted local RDS list. Supply `data`
(the database accepted by loadData), `closure` (character vector), named
numeric `shocks`, `backend`, `variables`, `gtap = TRUE` and optionally
`swaps` (two arguments for swapClosure). Choose an available logical CPU
and a fresh private output directory. Intermediate solution files can
contain restricted data, especially after an interrupted comparison.

```sh
rtk python3 -B benchmarks/test_compare_builds.py
rtk python3 -B benchmarks/compare_builds.py --reference "$OLD_LIB" --candidate "$NEW_LIB" \
  --case "$PRIVATE/case12.rds" --tablo "$TABLO" --regions 12 --cpu 3 \
  --output "$PRIVATE/comparison12"
```

Each of six balanced blocks uses fresh single-threaded workers with a
fixed seed and the same CPU. Use `--intermediate LIB` with multiples of
six blocks to balance all permutations. Use `--profile` in a separate
directory for 10 ms R profiles. The runner compares one sparse step with
position caching disabled. It checks solver acceptance, residuals, index,
solution, compact outputs and updated GTAP headers before recording
ratios to the reference. The maximum absolute gap allowed is 1e-6.
Inspect builds.csv, samples.csv and pairs.csv together. Peak memory is
process high-water RSS in MiB through the solve. Timings are seconds.

At 48 regions and above the default is four pairs. The runner takes an
exclusive lock and measures ten seconds before each worker. The core
and its siblings must be at most 5% busy with no swap traffic, a readable
frequency, one-minute load below 1 and at least 9000, 13000 or 18500 MiB
available at 48, 64 or other large sizes respectively. A busy sibling,
swap traffic, frequency variation above 10%, available memory below
4096 MiB or load above 1.5 during a large block stops further blocks.
Check deferred.txt and require a complete clean run before interpreting
large results. Smaller runs can finish on a shared host. Treat those
ratios as exploratory and inspect the issues column even on usable pairs.
