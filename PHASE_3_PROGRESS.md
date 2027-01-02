# Phase 3 progress

## Starting point

Phase 3.1–3.5 are approved sequentially. Branch `codex/phase-3-1-collections` starts from clean remote `codex/aangan-cloud` at `17f4c78b51b311694e9c11c0bbef028c67e6a359`. Phase 1 deferrals and Phase 2 manual acceptance/local-only sync limits remain in `PHASE_1_REPORT.md` and `PHASE_2_REPORT.md`. The last unchanged-source evidence is clean Flutter analysis, 181 tests and PR #29 exact-head Windows CI/release/startup.

## Phase 3.1 — customer collections

Plan: reuse posted sales, payments, returns and advance allocations for an as-of invoice ageing report. Historical settlement dates must come from the actual payment or allocation journal; missing dated history will be identified rather than guessed. Keep unallocated advances and return credits separate from invoice dues. Add dated promise records and collection forecasts without posting accounting entries. Reuse Payments and Reports UI, add permission gates, search/filter and empty states. Test exact balances, date boundaries, persistence and duplicate prevention before full regression, review, Windows CI and a focused PR. Next task after merge: 3.2 customer reminders.

Core checkpoint `0832230` is pushed. The Collections page and promise action now use the existing report/payment permissions and encrypted save/audit path. Focused regressions verify a posted ₹118 sale with ₹50 receipt leaves ₹68 receivable and stock 9, as well as ₹147/₹129/₹109 as-of balances across receipt, return and later advance allocation. Tests cover bucket boundaries, separate unapplied advances and return credit, late-settled missed promises, search, empty states, permission-gated actions and encrypted reopen. Historical gaps are flagged, and promise records are local-only. Full analysis/regression, review and exact-head Windows CI are next. No accounting entry is created by report or promise recording.

Review found that a net-zero current FX adjustment can hide earlier revaluation and that a foreign advance's historical base carrying value cannot safely be inferred from its current amount. New focused tests verify both are flagged instead of shown as exact historical ageing. The earlier full run passed 192 tests on its source checkpoint; final source verification remains due after these safeguards.

Final Phase 3.1 source passed clean `flutter analyze` and all 194 tests. Review found no ledger, stock, due, dependency, encryption, database-version or sync-protocol mutation from generating reports or recording promises. The promise collection is device-local. Affected current contact balances without complete bill/credit detail and uncertain historical FX or settlement values are visibly flagged. Exact-head Windows CI/release and a clean PR merge are the remaining gates before Phase 3.2.
