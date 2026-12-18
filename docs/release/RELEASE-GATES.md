# Release Gates

## Canonical release boundary

Rights-Gate-Status: cleared
Intentional-Blockers: NONE

The executable source of truth is `tools/check_release_gates.R`. It evaluates
the exact integrated evidence version before any legacy result, then validates
rights, accepted public-domain evidence, freshly extracted source and Git
provenance, every public attribution destination, strict name evidence, the
authoritative package-license selection and its compatibility status, approved
governance, and the canonical repository boundary as one fail-closed decision.

The selected package license is GPL-3.0-or-later. The dependency/native
compatibility audit and maintainer-confirmed upstream alias disposition are
recorded in the canonical license and attribution records. Their former
intentional blocker set is now empty. Fresh source/ledger consistency, exact
artifact qualification and publication authority remain required; stale evidence
or an unexpected failure is never converted into success.

| Gate | Evidence | Passing predicate | Blocking result |
| --- | --- | --- | --- |
| Integrated contract | `RIGHTS.md` | Exactly one `Integrated-Evidence-Version: 1` before any base eligibility is consulted | `INTEGRATED_EVIDENCE_VERSION_INVALID` |
| Rights and policy parity | `RIGHTS.md`, this file | Cleared scoped basis, exact upstream identity, complete provenance marker, and identical intentional blockers | `RIGHTS_RELEASE_STATUS_MISMATCH` or `INTENTIONAL_BLOCKERS_MISMATCH` |
| Public-domain response | `UPSTREAM-RESPONSE.md`, `RIGHTS.md` | Exact URL, owner association, statement, scope, and whole-document hash | `PUBLIC_DOMAIN_EVIDENCE_INCOMPLETE` or `PUBLIC_DOMAIN_EVIDENCE_HASH_MISMATCH` |
| Current-source provenance | `tools/provenance_inventory.R`, `EXPECTED-KEYS.csv`, `PROVENANCE.csv`, evaluated `R/`, `src/` and `inst/cpp/` | Check the exact keys, expression hashes, generator lists, review fields, Git evidence and origins. Verify first occurrences of indexed definitions against full Git history and resolve inherited keys against the scoped upstream tree. The standalone check separately requires the raw manifest and both approval records. The integrated gate verifies them during source review. | `PROVENANCE_*`, `SOURCE_MANIFEST_MISMATCH` or `SOURCE_REVIEW_INVALID` |
| Attribution contract | `ATTRIBUTION.md`, `PROVENANCE.csv`, `INVENTORY-REVIEW.csv`, `REVIEW-BASE.dcf` | The ledger count and both file checksums match. Preserve the pinned history and cover the exact changes, including removals and metadata revisions, once each. New decisions bind the complete before and after records by SHA-256. Each role and blocker resolves to reviewed evidence. Roles are limited to `aut`, `ctb`, `cph` and `cre`. | `PROVENANCE_HISTORY_INVALID`, `ATTRIBUTION_EVIDENCE_MISSING`, `ATTRIBUTION_DESTINATION_MISMATCH`, `ATTRIBUTION_ROLE_UNREVIEWED` or `ATTRIBUTION_BLOCKER_INVALID` |
| Attribution destinations | `DESCRIPTION`, `README.md`, `inst/CITATION`, `PROVENANCE.csv`, `CONTRIBUTORS.md`, `NEWS.md` | All six files exist and retain the exact reviewed people, roles, and evidence-key set | `ATTRIBUTION_DESTINATION_MISSING` or `ATTRIBUTION_DESTINATION_MISMATCH` |
| Successor name | `NAME-CHECK.md`, `tools/check_name_availability.R` | The strict shared report verifier accepts version, timestamp, raw hashes, detail completeness, query identity, parent signatures, and review; release readiness additionally needs a fresh release-kind report | `NAME_TOOL_LOAD_FAILED`, `NAME_REPORT_INVALID`, or `NAME_REPORT_STALE` |
| Governance identity | `GOVERNANCE.md` | Exact approved maintainer, contact, release authority, security route, reviewer, and date | `GOVERNANCE_IDENTITY_UNAPPROVED` or `GOVERNANCE_SECURITY_ROUTE_MISSING` |
| Repository boundary | `REPOSITORY.md` | Exact owner/name/URL/issues pair, private-development boundary, and every external action remains not authorized | `REPOSITORY_URL_MISMATCH`, `REPOSITORY_ISSUES_MISMATCH`, or `REPOSITORY_BOUNDARY_INVALID` |
| Package metadata | `DESCRIPTION`, governance/repository evidence, `_pkgdown.yml` | Package name is `GEModelR`; approved maintainer and issue tracker match; `DESCRIPTION` lists the canonical repository URL and, when configured, the exact pkgdown URL | `DESCRIPTION_IDENTITY_MISMATCH`, `DESCRIPTION_URL_MISMATCH`, or `DESCRIPTION_ISSUES_MISMATCH` |
| Package license | `docs/provenance/LICENSE-DECISION.md`, `docs/release/LICENSE-DECISION.md`, `DESCRIPTION`, `GOVERNANCE.md`, `inst/CITATION`, reviewed dependency audit | Both version-1 records are required. Their DESCRIPTION expression, reviewer, and review date agree; the release record's SPDX identifier maps to that R expression, its authority and citation targets are the canonical under-root files, and its blocker set equals the live blockers. Provenance retains its `pending`/`selected`/`reviewed` state machine; the release record may use the distinct `selected` or `reviewed` lifecycle label when a decision exists. A final provenance `reviewed` transition still requires a safe under-root audit path, exact MD5, and no dependency blocker. | `LICENSE_DECISION_*`, `LICENSE_RELEASE_DECISION_*`, `LICENSE_RELEASE_BLOCKER_MISMATCH`, or `DESCRIPTION_LICENSE_MISMATCH` |
| Sensitive evidence | Release and provenance evidence trees | No credential, private-correspondence, proprietary-model, or giant-result indicator | `SENSITIVE_EVIDENCE_CLASS` |

## Superseded request checkpoint

`docs/provenance/UPSTREAM-REQUEST.md` is retained as hash-bound historical
planning evidence and is marked `superseded-do-not-post`. It is not a release
predicate and no second upstream request is required or authorized. The accepted
public response is scoped to the audited upstream-authored baseline.

## Command contracts

- `Rscript --vanilla tools/check_release_gates.R --offline` evaluates the full
  local evidence graph and exits nonzero while any blocker remains.
- `Rscript --vanilla tools/check_release_gates.R --assert-blocked` exits zero
  only when the repository is blocked, every evidence parser passes, and the
  reason codes exactly equal the intentional blocker list.
- `Rscript --vanilla tools/check_release_gates.R --root PATH ...` evaluates an
  isolated evidence root. A synthetic root can prove that all predicates are
  reachable without changing the checked-in release state.
- `Rscript --vanilla tools/check_release_gates.R --self-test` checks the legacy
  rights alternatives and malformed/sensitive fixtures without network access.

The integrated regression contract constructs a complete temporary R source
tree, initializes and commits its local Git history, then derives expected keys,
expression hashes, provenance rows, attribution destinations, strict
release-kind name evidence, governance, repository, and both license records
from that fixture. The records must agree with `DESCRIPTION` and each other,
and the release record's `Outstanding-Blockers` is compared as a set with the
current gate blockers. It does not import checked-in mutable ledgers.
Table-driven mutations assert stable reason codes for missing or conflicting
release-record fields and every integration boundary, while temporary roots
are removed after each assertion.

A fresh release-kind name report is required before a blocker-free root can be
release-ready. Even a technically ready result does not create, reserve, change,
or publish a repository: every such action requires its separate human
authorization.

Diagnostics report stable field names and reason codes only. Evidence contents,
credentials, private correspondence, and proprietary model data are never
printed.
