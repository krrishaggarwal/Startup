# Phase 1 progress

Current task is Phase 1 closure on codex/phase-1-closure. PRs #3–#19 are merged. Resume from the latest entry below.

## Completed
- Phase 1.1 merged through PR #3 at 16dd54f. Analysis clean, 106 tests passed, Windows release CI 52998270202 passed.
- Phase 1.2 merged through PR #4 at 3ee0a23. Analysis clean, 108 tests and posting verifier passed. Windows release CI 53022631490 passed. Original posting reconciliation now accounts for subsequent settlement and advance allocation.

## Historical starting task
Phase 1.3 on codex/phase-1-3-returns-cancellations. The user approved return credit application and refunds, including partial use, through the expanded authorization. Implement dedicated journals linked to the return and derive available credit from journal history. This preserves the existing return and avoids introducing a fictional payment. Keep the original GST and valuation postings.

## Verification limits
Desktop workflows, physical Windows devices and full process restart require further evidence. Phase 1.3–1.10 remain open. Use synthetic data. Run analysis, the full suite, review and Windows CI for every task PR before merging into codex/aangan-cloud. Fetch after each merge. Continue sequentially and record exact next steps here.

## Phase 1.3 decisions and scope

Return credit use is journal-based, with immutable source links and no synthetic cash record. Available credit derives from the return's advance journal entry less its application and refund entries. Applications currently accept same-party business-currency invoices. Foreign invoice targets need an FX settlement extension. Credit operation IDs prevent duplicate retries, and available amounts prevent excess consumption. Sync rejects overspent credits atomically and defers conflicting packages involving credits for review. This is intentionally conservative because timestamp conflict resolution can otherwise combine incompatible financial states.

Payments exposes Return credits. Only the payments permission permits use. The dialog prevents overlapping credit operations. Refunds change party balances and cash/bank. Applications reclassify advances and settle invoice dues while preserving the net party balance. The existing GST return postings and purchase weighted-average-cost behavior remain authoritative.

Two party scenarios cover ₹236 invoices paid ₹177, a ₹118 return, ₹59 available credit, full refund and full application alternatives, partial application/refunds, encrypted reopen and concurrent overconsumption rejection. Order cancellation tests cover open and partly fulfilled sales/purchase orders, preserving posted books and rejecting retries. Period-close controls were not found in the current posting implementation and remain a documented gap.

## Latest verification
Phase 1.3 analysis clean, 114 automated tests passed and standalone sync verifier passed. The return and order scenarios use synthetic data. Next create the task PR, wait for Windows analysis, tests, release build and artifact upload, inspect reviews and mergeability, then merge when all conditions pass. Fetch codex/aangan-cloud and start Phase 1.4 expense validation, cash/bank and cost-centre reconciliation, persisted P&L and failed-save handling. Phase 1.3 remains Partial for period-close and manual acceptance evidence.

## Phase 1.3 integration
PR #5, commit 6102e34, merged after Windows CI 53024472251 passed analysis, tests, release build and artifact upload. No review comments or unresolved conflicts. The fetched development branch contains the implementation. Phase 1.4 is now active on codex/phase-1-4-expense-reliability.

## Phase 1.4 verification
The focused expense scenario passed. It verifies ₹300 total expense and loss, ₹180/₹120 cost-centre allocations, ₹100 cash and ₹200 bank reduction. A manifest staging write failure leaves saved expenses unchanged, and retry succeeds. No app defect was confirmed. Full suite and Windows CI are the next gates.

Phase 1.4 local analysis clean and all 115 tests passed. Create the task PR and verify Windows CI before merging. Next task is 1.5 workspace restart, persistence, login/lock/recovery and interrupted-operation safety.

## Phase 1.4 integration and Phase 1.5
PR #6 merged at 0f85520 after Windows CI 53025409094 passed. Current task is Phase 1.5 on codex/phase-1-5-persistence-reliability. A regression demonstrated that nested mutation immediately after save changed persisted stock from the intended 10 to 999. Save now takes a JSON deep copy before its first await. The focused regression passed, including wrong-key rejection, recovery of a prior authenticated manifest and reopening in a separate Dart process. Encryption formats and derivation are unchanged. Full Windows application restart and installed/portable continuity remain unverified. Next run analysis, the full suite and Windows CI, then integrate the task and continue Phase 1.6 backups and isolated restore.

Phase 1.5 analysis clean and all 116 automated tests passed. The task PR must pass Windows CI before merging. Keep manual Windows, login/lock and hardware acceptance gaps open.

## Phase 1.5 integration and Phase 1.6
PR #7 merged after Windows CI 53026416037 passed analysis, 116 tests, release build and artifact upload. The development branch was fetched and the merged commit verified. Phase 1.6 is active on codex/phase-1-6-backup-restore. Verify self-contained encrypted backup restore in isolation, financial/inventory reconciliation and corruption rejection before touching live state.

## Phase 1.6 coverage
Added cash and credit backup scenarios using the Phase 1.1 fixture. Exported backups are self-contained, restored without source shards and reconciled after reopen. Corruption and wrong-key rejection are verified before writing replacement books. The focused wrong-key assertion was refined to the actual FormatException result. UI credentials, pre-restore safety-copy acceptance, automatic backup schedules and physical-drive restore remain open. No app change has been required for this bounded scenario.

Phase 1.6 analysis clean and all 118 tests passed. Create the task PR and verify Windows CI before integration. Phase 1.7 navigation and common workflows follows the merge. Preserve open acceptance gaps in the tracker.

## Phase 1.6 integration and Phase 1.7
PR #8 merged at 1679071 after Windows CI 53027469035 passed. The development tip was fetched and verified. Phase 1.7 adds a shared header New menu so common entry workflows are reachable without page navigation. It filters role permissions and delegates to the existing handlers. New UI lives in lib/ui/workspace_actions.dart, with tests for role filtering, dispatch and absence when no actions are allowed. Beginner walkthrough remains open.

Phase 1.7 analysis clean and all 120 tests passed. Create the task PR and verify Windows CI before merging. Then begin Phase 1.8 inline validation and preserving invalid form input, using a reusable dialog in lib/ui and the current fields-dialog callers.

## Phase 1.7 integration and Phase 1.8
PR #9 merged at 6d1aee8 after Windows CI 53028419615 passed. Phase 1.8 extracted the shared fields dialog to lib/ui/fields_dialog.dart. It now validates before closing, retains entered values on error, requires names and supports caller validators. Expense amount errors appear inline. The widget regression passed for blank name, invalid amount, preserved input, dropdown selection and successful correction. Existing empty states remain available. Complete custom form and desktop accessibility walkthroughs remain open.

Phase 1.8 analysis clean and all 121 tests passed. Create the task PR and verify Windows CI before merging. Next add permission-aware global search, keyboard entry and lock shortcuts in Phase 1.9, then combined regression and the final Phase 1 evidence cross-check in 1.10.

## Phase 1.8 integration and Phase 1.9
PR #10 merged at dda3c0a after Windows CI 53029431785 passed. Phase 1.9 adds permission-aware global search for products, contacts and sales/purchase documents, with reports permission additionally required for financial documents. Results contain titles and record types, with a 100-result limit. Selection rechecks current session, permission and record identity. Ctrl+K opens search and Ctrl+Shift+L locks. Lock closes transient routes and guards against an in-flight save restoring data into a locked session. No encryption/authentication format changes. Tests cover permission filtering, search field boundaries, empty/no-match feedback, correction and selection. Full Windows keyboard and focus walkthrough remains open.

Phase 1.9 analysis clean and all 124 tests passed. Create the task PR, verify Windows CI, review and merge. Then perform Phase 1.10 combined transaction/recovery regression, full source-of-truth cross-check and consolidated evidence report.

## Phase 1.9 Windows CI diagnosis
PR #11 at dcd4b87 passed local analysis and 124 tests, but Windows run 53030441588 failed in Test. Both GitHub log download routes were denied by the Cloud network. The only initial annotation was exit code 1. Added failure-only CI annotations containing the tail of the captured test output while preserving the test command and exit status. The next run must establish the actual failure and pass before integration.

## Phase 1.9 integration and Phase 1.10
PR #11 merged at f473efb after diagnostic Windows CI 53030981247 passed. The prior run's test failure remains unexplained because raw logs were unavailable. The development branch was fetched and verified. Phase 1.10 adds a combined purchase/sale/receipt/return/order-cancel/expense/reopen/restore scenario. Closing figures are inventory ₹970, AR ₹390, AP ₹944, cash ₹900, bank ₹200 and profit ₹170. Automatic backup tests verify five-copy retention, preserved unrelated files and visible failure after a committed save.

Accounting-year and login-limiter verifiers passed. The Portable-path verifier incorrectly assumed a Windows root for a Linux temporary path. Its expectation now follows platform policy, retaining Windows checks and adding an explicit Windows CI step. Full-suite and final Windows CI are the next gates. The report contains the complete original requirement cross-check and remaining manual/workflow gaps.

## Final-suite failure resolved
The first Phase 1.10 full run failed on the backup test's assertion that the encrypted file never contains the short substring Tea. Encoded ciphertext can contain that text by coincidence. The assertion now checks the serialized plaintext name field, preserving the intended check without a random substring collision. This explains the observed local failure. The earlier Windows failure has unavailable logs and remains unconfirmed.

## Final local verification and exact resume point
Analysis clean and all 126 automated tests passed after correcting the flaky assertion. Accounting-year, login-limiter, Portable-path and Portable KDF compatibility verifiers passed. Create the Phase 1.10 PR, verify Windows analysis/tests, explicit Portable volume verifier, release build and artifact upload, review and merge only when all gates pass. Fetch and confirm the task commit is in codex/aangan-cloud. Once that merge is verified, use PHASE_1_REPORT.md for the remaining Windows/manual/device acceptance and workflow gaps. Keep Phase 1 Partial. Continue within Phase 1 only.

## Final pull request
Phase 1.10 is PR #12, https://github.com/krrishaggarwal/Startup/pull/12, with implementation verification checkpoint 5a5fa08. The PR's current checks and merge state are authoritative. A documentation follow-up records this link before the final CI gate. After all checks pass, merge the exact checked head into codex/aangan-cloud, fetch and verify ancestry and a clean working tree. The remaining acceptance checklist is in PHASE_1_REPORT.md.

## Resumed checkpoint
PR #12 merged at ccdd1f6 after Windows run 53032942073 passed analysis, all tests, Portable volume checks, release build and artifact upload. Fetched the updated branch and verified ancestry. There were no unfinished changes or other pending PRs. Completed tasks have not been repeated.

The remaining automatable Phase 1.3 gap is foreign invoice return-credit application. Regression tests first failed on the previous base-currency restriction. The implementation now reuses allocateForeignPaymentToInvoices and the existing advance reclassification journal builder, using saved effective rates. Missing rates and excess settlement reject the draft. Customer/supplier FX gain/loss and contact balances follow existing settlement policy. No cash movement is invented. Full and partial settlement, unchanged bank balances and encrypted reopen are checked next.

## FX follow-up verification
Local Flutter analysis is clean and all 132 tests passed. Four customer/supplier full/partial FX cases verify ₹100 credit consumption, ₹80 carrying settlement, ₹20 gain/loss, ₹18 residual credit, no bank movement, encrypted persistence and backdated revaluation to ₹90 carrying value. Two interest tests compare non-cash credit history with equivalent dated settlement history and also verify older base-currency journal read compatibility. Existing payment, FX, interest and sync suites pass.

Next create the focused follow-up PR targeting codex/aangan-cloud, verify its actual Windows CI and review results, and merge only after all gates pass. Then inspect the remaining Phase 1 acceptance gaps. PR #12 is already merged and must not be repeated.

## Return reconciliation follow-up
PR #13 merged at 1302111 after Windows run 53102814404 passed analysis, all 132 tests, Portable checks, release build and artifact upload. Fetched the development branch and verified ancestry.

A new regression confirmed valid purchase returns with weighted-average carrying cost different from invoice price produce a false integrity warning. The report now reconciles the net Inventory and Purchase price variance entries against the taxable return amount. Existing tax and journal checks remain active. The three fixtures use original costs ₹40, ₹100 and ₹200, producing positive, zero and negative price variance. Deliberate journal damage must still be reported. The posting and valuation calculation is unchanged. Run the full suite and Windows CI before integrating this focused task.

Return reconciliation follow-up analysis is clean and all 135 automated tests passed. Create its task PR, verify actual Windows CI, review and merge. The next automatable usability gap is return-credit cross-field validation before closing the dialog, preserving amount and selection after an error.

## Return-credit form follow-up
PR #14 merged at 8d91eac after Windows run 53103712572 passed analysis, all 135 tests, Portable checks, release build and artifact upload. Fetched the updated development branch and verified ancestry.

Shared fields dialogs now accept cross-field validation. The return-credit form validates a discarded domain draft before closing, retaining entered values on invalid amount, invoice choice or missing-rate errors. The actual save rechecks current books. Invoice labels include currency. The widget test verifies retained amount and invoice selection, inline errors and successful correction. Focused form tests passed. Run full analysis/tests and Windows CI before integrating.

Return-credit form follow-up analysis is clean and all 136 tests passed. Create the focused PR and verify Windows CI before merging. The next acceptance inspection is pending login/unlock submissions and recovery controls using synthetic widget callbacks, preserving existing authentication behavior.

## Authentication UI follow-up
PR #15 merged at 19cfe18 after Windows run 53104787580 passed analysis, all 136 tests, Portable checks, release build and artifact upload. Fetched the development tip and verified ancestry.

Widget regressions reproduced duplicate keyboard submissions and setState-after-dispose failures on login, owner setup and Portable unlock. Each UI now permits one pending submission and checks mounted before rendering a late failure. Seven widget cases cover pending submissions, retained failed input, late failures after navigation and missing-key portable recovery without deletion controls. Focused cases passed. Run the full suite and actual Windows CI before integrating.

Authentication UI follow-up analysis is clean and all 143 tests passed. Create the focused PR and verify Windows CI before integration. The next acceptance task is investigating whether the existing Windows runner can exercise compiled-app startup, lock/login and restart using built-in Windows UI Automation. This may reduce the remaining full-application evidence gap while keeping physical-drive and human-review checks explicit.

## Compiled Windows application acceptance
PR #16 merged at 7c6ebdc after Windows run 53105788474 passed analysis, all 143 tests, Portable checks, release build and artifact upload. Fetched the development tip and verified ancestry.

Added a Windows UI Automation startup probe using built-in Windows PowerShell assemblies. It launches only the freshly built application, checks its main window and reports its accessible controls through check annotations. It closes only the process it started. This is an initial capability probe for subsequent startup/lock/login/restart acceptance. No manual Windows or physical-drive result is implied. Linux has no PowerShell runtime, so Windows CI is required to verify the script and actual application behavior.

Compiled Windows startup probe local analysis is clean and all 143 tests passed. PowerShell script execution and UI Automation require the Windows CI host. The initial probe must report the actual window and control tree before extending it to a full workflow. Keep all application-level acceptance unverified until its assertions pass.

## Windows startup probe result
PR #17 at 005502d passed Windows run 53106774155, including compiled release startup. The expected Aangan Business window opened and remained running. UI Automation exposed one FLUTTERVIEW pane and no form controls. The next probe requests the legacy accessibility pattern and waits for the semantic tree before concluding whether full UI driving is available. Setup, lock/login and restart acceptance remain unverified.

## Windows accessibility probe recovery
The e6daf91 run failed because Windows PowerShell does not provide the managed LegacyIAccessiblePattern type. The app and release build passed. Replaced that unsupported managed API with native oleacc AccessibleObjectFromWindow requests, retaining client references while waiting for semantics. This uses built-in Windows APIs and adds no dependencies. PR #17 remains unmerged until the current head passes.

## Native accessibility result and next probe
The bf3f765 run 53108093579 passed, including native accessibility requests and compiled startup. UI Automation still reported one FLUTTERVIEW pane. The next probe temporarily enables the hosted user's screen-reader flag, restores it afterward with verification, reports native child counts and captures the application window for diagnosis. It operates only in the ephemeral Windows CI host. This establishes whether controls are unavailable or the client interface needs another route. Full workflow acceptance remains open.

## Rendered startup and active-client probe
Run 53108972146 passed startup and restored the hosted screen-reader flag. A captured window image confirmed rendered app content, while UI Automation still exposed only FLUTTERVIEW and native clients each reported one child. The next safe alternative registers an active UI Automation focus listener, as assistive clients do, and makes the screenshot client DPI-aware. Native client, listener and screen-reader state are cleaned up after the owned test process. Full workflow acceptance remains open.

## Compiled startup scope and next acceptance task
Run 53109775591 passed analysis, 143 tests, Portable volume checks, release build, compiled startup and artifact upload. The active listener reported true, yet the Windows accessibility tree still exposed only FLUTTERVIEW with one native child. It did not provide setup, lock or login controls. PR #17 now uses a bounded startup assertion and process cleanup; it makes no claim about those workflows. The next CI run must verify this final head before merge. After integration, the first unfinished acceptance work is full application setup/lock/login/restart on Windows, plus physical installed/portable backup/restore and a beginner form/keyboard walkthrough. Explore a Flutter-native integration harness or a real interactive Windows host without adding dependencies or weakening production access controls. Keep Phase 1 Partial.

## Compiled startup integration and Orders guidance
PR #17 merged at beb8e09 after Windows run 53157379335 passed analysis, all 143 tests, Portable volume checks, release build, startup window assertion and artifact upload. The fetched development branch contains the checked commit. The next automatable Phase 1.8 gap is role-appropriate Orders empty guidance. A widget regression first failed because a user with no order creation action was told to create an order. The page now derives its message from the two existing creation permissions and keeps search misses separate. Two focused widget tests pass. Next run full analysis/tests, review and Windows CI on a focused PR before merging. Full Windows setup/lock/login/restart, physical drive recovery and beginner walkthrough remain open.

Orders guidance follow-up local analysis is clean and all 145 tests pass. Diff review found only display text, widget tests and documentation; no posting, permissions, data storage, encryption or dependency changes. Create the focused PR and verify Windows CI before merging.

## Orders integration and remaining acceptance
PR #18 merged at bcef23f after Windows run 53158809718 passed analysis, all 145 tests, Portable volume checks, release build, compiled startup and artifact upload. The fetched development branch contains the checked commit and has no unfinished changes. All ten original Phase 1 task areas have automated coverage; Phase 1 stays Partial.

The first unfinished task is full application acceptance on interactive Windows, starting with synthetic setup, lock, login and process restart, then transaction forms and expected accounting figures. A compiled release window starts on hosted CI, but its accessibility tree exposes only FLUTTERVIEW, so that runner cannot verify the form workflow. Portable unplug/replug and cross-PC restore require removable media and a second Windows PC; a newcomer walkthrough requires a reviewer. Closed-period behavior and broader posted-voucher corrections need an approved accounting policy before implementation. See PHASE_1_REPORT.md for the exact remaining gates. Next run local analysis/tests and Windows CI on this documentation PR, review and merge only if all pass. Stop at the access/policy blocker without marking Phase 1 complete or beginning Phase 2.

Acceptance handoff local Flutter analysis is clean and all 145 tests pass. The documentation diff has no code, dependency, schema, encryption or posting changes. Windows CI and PR review remain the merge gates.

## Phase 1 closure
PR #19 merged at 4672e95 after Windows run 53160021999 passed analysis, all 145 tests, Portable volume checks, release build, compiled startup and artifact upload. The fetched development branch matches that merge and has no open PRs or unfinished changes.

On 2027-01-01, the user confirmed completion of manual testing on their Windows laptop and satisfaction with the functionality tested. This is general user-reported acceptance, separate from the automated Flutter and Windows CI evidence. No individual scenario, accounting figure, backup drill, portable device or newcomer result was supplied. Close Phase 1 delivery with the specific acceptance and policy gaps in PHASE_1_REPORT.md explicitly deferred or unverified. Keep tracker rows Partial where their own evidence is missing. Do not implement closed-period or broader posted-correction policy without approval. No Phase 2 implementation is authorized; prepare its plan after closure and wait for approval.

Closure documentation has a clean diff. Local Flutter analysis found no issues and all 145 automated tests passed. [PR #20](https://github.com/krrishaggarwal/Startup/pull/20) targets codex/aangan-cloud. Verify its exact Windows CI run and review state, then merge only if every required gate passes. Fetch the merged branch before preparing the Phase 2 plan.
