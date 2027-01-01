# Aangan Phase 1 verification report

Phase 1 delivery is closed with explicit deferrals. Development and automated checks cover all ten task areas; individual features with material gaps remain Partial.

## User acceptance and evidence boundary

On 2027-01-01, the user reported completing manual Phase 1 testing on their Windows laptop and being satisfied with the functionality tested. This is a general, user-reported acceptance of that tested functionality. The user did not provide a scenario-by-scenario record, accounting figures, screenshots, test dates or a list of devices. No individual acceptance gate below is marked passed solely from that statement.

Automated verification is separate. The Phase 1 pull requests passed their cited Flutter analysis, full test suite and Windows CI release gates. The final pre-closure suite contained 145 passing tests. The hosted Windows startup probe checked that the compiled release opened its window; it did not drive the application forms.

## Delivered work

- Sales/purchase and payment regressions reconcile exact stock, valuation, dues, journals, audit and encrypted reopening.
- Return credits support full and partial use through linked applications and recorded refunds. Duplicate/excess use is rejected. Sync rejects overspent credits and defers conflicting packages involving credits for review.
- Expenses have category, Cash/Bank/UPI, cost-centre P&L and failed-save regressions.
- Queued saves capture nested data before yielding. Caller edits after save invocation cannot change the saved snapshot.
- Backup tests cover isolated restore, corruption/wrong-key rejection, five-copy retention, unrelated-file preservation and visible automatic-backup failure after a safe save.
- The header New menu exposes role-permitted common workflows from every page.
- Shared forms retain invalid input and display inline errors. Expense amounts validate before closing.
- Global search filters products, people and documents by role. Financial documents additionally require report access. Ctrl+K opens search and Ctrl+Shift+L locks.
- Lock closes transient routes. An in-flight save cannot repopulate a locked session.
- Windows test failures now emit accessible annotations. Portable-path diagnostics use platform-specific expectations and run explicitly on Windows CI.

## Merged task evidence

Every merged task passed local Flutter analysis, its full automated suite, and Windows CI release build and artifact upload.

| Task | PR | Local tests | Passing Windows run |
| --- | --- | --- | --- |
| 1.1 Sales/purchases | [3](https://github.com/krrishaggarwal/Startup/pull/3) | 106 | [52998270202](https://github.com/krrishaggarwal/Startup/actions/runs/52998270202) |
| 1.2 Payments | [4](https://github.com/krrishaggarwal/Startup/pull/4) | 108 | [53022631490](https://github.com/krrishaggarwal/Startup/actions/runs/53022631490) |
| 1.3 Returns/cancellations | [5](https://github.com/krrishaggarwal/Startup/pull/5) | 114 | [53024472251](https://github.com/krrishaggarwal/Startup/actions/runs/53024472251) |
| 1.4 Expenses | [6](https://github.com/krrishaggarwal/Startup/pull/6) | 115 | [53025409094](https://github.com/krrishaggarwal/Startup/actions/runs/53025409094) |
| 1.5 Persistence | [7](https://github.com/krrishaggarwal/Startup/pull/7) | 116 | [53026416037](https://github.com/krrishaggarwal/Startup/actions/runs/53026416037) |
| 1.6 Backup/restore | [8](https://github.com/krrishaggarwal/Startup/pull/8) | 118 | [53027469035](https://github.com/krrishaggarwal/Startup/actions/runs/53027469035) |
| 1.7 Workflows | [9](https://github.com/krrishaggarwal/Startup/pull/9) | 120 | [53028419615](https://github.com/krrishaggarwal/Startup/actions/runs/53028419615) |
| 1.8 Forms | [10](https://github.com/krrishaggarwal/Startup/pull/10) | 121 | [53029431785](https://github.com/krrishaggarwal/Startup/actions/runs/53029431785) |
| 1.9 Search/keyboard | [11](https://github.com/krrishaggarwal/Startup/pull/11) | 124 | [53030981247](https://github.com/krrishaggarwal/Startup/actions/runs/53030981247) |

Task 1.10 added combined transaction/recovery and automatic-backup regressions. Local Flutter analysis was clean and all 126 tests passed at that checkpoint. Accounting-year, login-limiter, Portable-path and Portable KDF compatibility verifiers passed. [PR #12](https://github.com/krrishaggarwal/Startup/pull/12) merged after [Windows CI 53032942073](https://github.com/krrishaggarwal/Startup/actions/runs/53032942073) passed. Later follow-ups raised the full suite to 145 tests.

An earlier Phase 1.9 Windows test run failed. Both log-download routes were denied by the Cloud network. Its initial annotation reported only exit code 1. The diagnostic run passed. The first Windows failure remains unconfirmed. A later local run reproduced a flaky backup assertion that searched encoded ciphertext for the short substring Tea. That assertion now checks the serialized plaintext field instead. Future failures expose captured output through check annotations.

## Combined accounting fixture

The combined test purchases stock, posts a discounted sale, collects ₹200, returns 1 kg tea, cancels an open order and records ₹100 rent. The same figures must survive encrypted reopening, isolated restore and a rejected corrupt restore.

| Closing figure | Expected |
| --- | --- |
| Tea / coffee | 17 kg / 3 kg |
| Inventory | ₹970 |
| Receivables / payables | ₹390 / ₹944 |
| Cash / bank | ₹900 / ₹200 |
| Input CGST / SGST | ₹72 / ₹72 |
| Output CGST / SGST | ₹45 / ₹45 |
| Profit | ₹170 |
| Trial balance difference | ₹0 |

## Original requirement cross-check

The two Phase 1 bullets in aangan_full_prompt.md remain the scope. Evidence paths below are relative to test/ unless stated otherwise.

| Original requirement | Automated/source evidence | Remaining acceptance |
| --- | --- | --- |
| Sales/purchases | transaction_reliability_test.dart, combined regression | Windows form entry and reopen |
| Part payments | payment_reliability_test.dart, combined regression | Windows multi-invoice selection |
| Returns | return_credit_reliability_test.dart, existing FX/cost-centre tests | Windows FX credit-selection walkthrough |
| Cancellations | order_cancellation_reliability_test.dart, combined regression | Posted-voucher corrections beyond linked returns and closed-period controls |
| Expenses | expense_reliability_test.dart, cost-centre suite | Windows entry and failed-save feedback |
| Restart | workspace_snapshot_reliability_test.dart, separate Dart process | Full Windows app restart, lock/login and installed/portable continuity |
| Backup/restore | backup and automatic-backup tests, combined regression | UI credentials/safety-copy acceptance and physical-drive restore/unplug |
| Fix failures first | Posting reconciliation, snapshot isolation and lock/save race fixes | Monitor the unexplained initial Windows test failure |
| Navigation/common tasks | WorkspaceActions and role-filtered widget tests | Beginner walkthrough |
| Clear labels/inline errors | FieldsDialog, expense validator and widget test | Review all custom document forms |
| Keyboard use | Ctrl+K, Ctrl+Shift+L and standard Material focus controls | Complete Windows focus order/shortcut walkthrough |
| Global search | Core and widget search tests | Live Windows navigation acceptance |
| Useful empty states | Search prompts/no-match feedback, existing order/record/product/person states | Review with a new user |

## Decisions and review

Credit consumption uses immutable source-linked journals and existing encrypted journal storage. Applications target same-party invoices using existing settlement logic and saved effective exchange rates. Credit consumption is measured in business currency. Refunds record actual base-currency Cash/Bank/UPI movements. The original return, GST and valuation postings remain authoritative.

Conflicting sync packages involving credits require review because timestamp resolution could combine incompatible financial states. This conservative behavior still needs two-PC acceptance.

The work uses synthetic data and existing dependencies. The dependency lockfile, schema, encryption format and statutory policies retain their established definitions. All task PRs target codex/aangan-cloud.

## Resumption

PHASE_1_PROGRESS.md and FEATURE_TRACKER.md record the current checkpoint. Keep the acceptance gaps open until verified in the appropriate Windows environment and devices. Phase 2 requires a separate scope decision.

## Deferred and unverified requirements

| Gate | Required evidence |
| --- | --- |
| Full Windows application workflow | On an interactive Windows desktop with only synthetic books, complete first setup, lock/login, application exit and restart. Enter the combined purchase, sale, part receipt, return, order cancellation and expense through the visible forms. Reconcile the stock, dues, trial balance, audit and ₹970 inventory, ₹390 receivables, ₹944 payables, ₹900 cash, ₹200 bank and ₹170 profit from `test/phase_one_combined_regression_test.dart`. Record any difference before changing posting rules. |
| Backup and recovery UI | Export a manual encrypted backup, restore into an isolated workspace, compare all record collections and totals, then try a corrupt copy and wrong credential. Confirm the original remains usable and the pre-restore safety copy is visible. |
| Installed/Portable continuity | With a removable drive and a second Windows PC, verify allowed volume selection, unplug/replug handling, cross-PC reopen and restore. Keep test data separate from real business books. |
| New-user usability | Ask a first-time reviewer to use the common-action menu, sales/purchase/payment/return/expense forms, inline errors, empty states, keyboard focus, Ctrl+K search and Ctrl+Shift+L lock. Record the exact screen and action for any failure. |
| Posted corrections and closed periods | Obtain an accounting policy decision for correction and period-close semantics before implementing controls. Existing return and order-cancel regressions do not establish this policy. |

The hosted Windows CI verifies the compiled release opens its expected window and stays running. UI Automation exposed only the top Flutter pane, so CI has not verified the listed form workflow. None of these gates is marked passed by the automated startup check.

The user's general Windows acceptance does not establish which, if any, of these specific gates they exercised. Keep them deferred or unverified until their own evidence is recorded. Closed-period controls and broader posted-voucher correction semantics are an accounting-policy decision for a later approved task. Portable media and cross-PC recovery need the relevant physical devices. These deferrals do not change existing accounting or storage behavior.

## Resumed acceptance follow-up

The Phase 1.3 follow-up removes the foreign-invoice restriction by reusing the existing effective-rate settlement and FX journal logic. It preserves allocation details on the credit journal for dated revaluation and interest calculations. Older base-currency credit journals are read through their original invoice link and posted ledger entries. Local analysis is clean and all 132 tests passed. Windows CI is a merge gate for the follow-up PR.

## Purchase-return reconciliation follow-up

The integrity report previously assumed a purchase return credited Inventory at its original invoice value. Existing weighted-average-cost postings instead split that value between Inventory and Purchase price variance. The report now reconciles their net credit, including a debit variance, while retaining tax and balance checks. Three regression fixtures verify positive, zero and negative variance and detection of a damaged posting.

## Return-credit form follow-up

Cross-field validation now keeps the return-credit dialog open with entered amounts and invoice selections preserved. A pure domain draft validates amount limits, invoice selection and saved-rate availability before closing. Saving rechecks the current books. Invoice labels identify their currency.

## Resumed integration evidence

| Follow-up | PR | Local tests | Passing Windows run |
| --- | --- | --- | --- |
| Foreign return-credit settlement and dated history | [13](https://github.com/krrishaggarwal/Startup/pull/13) | 132 | [53102814404](https://github.com/krrishaggarwal/Startup/actions/runs/53102814404) |
| Purchase-return variance reconciliation | [14](https://github.com/krrishaggarwal/Startup/pull/14) | 135 | [53103712572](https://github.com/krrishaggarwal/Startup/actions/runs/53103712572) |
| Retained return-credit form input | [15](https://github.com/krrishaggarwal/Startup/pull/15) | 136 | [53104787580](https://github.com/krrishaggarwal/Startup/actions/runs/53104787580) |

Authentication UI regressions now cover duplicate pending submissions, failed input retention, late failures after navigation and missing-key recovery controls. [PR #16](https://github.com/krrishaggarwal/Startup/pull/16) passed 143 tests and [Windows CI 53105788474](https://github.com/krrishaggarwal/Startup/actions/runs/53105788474). [PR #17](https://github.com/krrishaggarwal/Startup/pull/17) verified the compiled release window on [Windows CI 53157379335](https://github.com/krrishaggarwal/Startup/actions/runs/53157379335). UI Automation exposed only the top Flutter pane on the hosted runner. Full Windows application restart, lock/login and physical installed/portable continuity remain acceptance requirements.
