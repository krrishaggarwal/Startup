# Phase 3 progress

## Starting point

Phase 3.1–3.5 are approved sequentially. Branch `codex/phase-3-1-collections` starts from clean remote `codex/aangan-cloud` at `17f4c78b51b311694e9c11c0bbef028c67e6a359`. Phase 1 deferrals and Phase 2 manual acceptance/local-only sync limits remain in `PHASE_1_REPORT.md` and `PHASE_2_REPORT.md`. The last unchanged-source evidence is clean Flutter analysis, 181 tests and PR #29 exact-head Windows CI/release/startup.

## Phase 3.1 — customer collections

Plan: reuse posted sales, payments, returns and advance allocations for an as-of invoice ageing report. Historical settlement dates must come from the actual payment or allocation journal; missing dated history will be identified rather than guessed. Keep unallocated advances and return credits separate from invoice dues. Add dated promise records and collection forecasts without posting accounting entries. Reuse Payments and Reports UI, add permission gates, search/filter and empty states. Test exact balances, date boundaries, persistence and duplicate prevention before full regression, review, Windows CI and a focused PR. Next task after merge: 3.2 customer reminders.
