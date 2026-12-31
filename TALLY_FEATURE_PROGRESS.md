# TallyPrime feature implementation status

Scope: one company only. Multiple-company books, company switching,
consolidation, and inter-company accounting are excluded. The app remains
Windows-only for this goal, local AI stays offline, Windows webcam QR scanning
is excluded, and GST returns continue through the GSTN Offline Tool workflow.

Statuses below are assigned only after checking the current source and relevant
tests. “Complete” means the named Aangan workflow is implemented and tested;
it does not claim full TallyPrime product parity or regulatory certification.

| Tally feature | Status | Evidence / remaining scope |
| --- | --- | --- |
| Credit limit management | Complete | Customer receivable and supplier payable caps, advance offsets, fully paid documents, profile exposure, master import, and historical Tally replay behavior are covered by `test/credit_limits_test.dart` and `test/tally_xml_credit_limit_test.dart`. |
| Cost centres and cost categories | Complete | Category/centre management, split allocations on sales and order fulfillment, expenses and manual income/expense journals, return reversals, cost-centre P&L, CSV/Excel/PDF export, and local sync are covered by `test/cost_centres_test.dart`. Historical/imported postings without saved allocations remain unallocated. |
| Profit centres and departmental accounting | Complete | Cost categories group centres for departmental reporting. Allocated journal income and expenses produce income, expense, and net-profit totals by centre/category; users can name categories and centres for their business units. Verified with `test/cost_centres_test.dart`. |
| Budgets and budget variance reporting | Complete | Create/edit/deactivate income and expense budgets for any date range, optionally by cost centre. Dashboard compares posted journal actuals with an explicitly disclosed even-day plan; closed periods show whether income missed/exceeded target or expense was over/under budget. Invalid centre references are visible for review, archived history is excluded, budgets sync locally, and both master records and variance reports export to CSV/Excel/PDF. Verified by `test/budgets_test.dart`, the full test suite, and analyzer. |
| Scenario management | Complete | Create/edit/activate named scenarios, include or omit actual books, and project Optional/Memorandum/Reversing Journals plus multi-line sales, purchases, receipts, and payments. Projections replay chronologically, recalculate weighted-average sale cost, enforce non-negative projected stock, update projected party balances and bill allocations, and leave actual books unchanged. Comparison includes P&L, balance sheet, cash, receivables, payables, and inventory. Encrypted storage, local sync, audit events, and CSV/Excel/PDF export are covered by `test/scenarios_test.dart` and `test/scenario_storage_test.dart`; analyzer, all 60 tests, and Windows Release build passed. |
| Interest calculations | Complete | Customer/supplier bill-wise interest supports due/invoice date basis, grace days, 360/365 day count, effective-date rate schedules, and dated payment/return changes. Asset/liability ledger interest supports debit, credit, or either balance, rate changes, optional imported journal history, simple or posted compounding, and period snapshots to prevent duplicate posting. Both paths post balanced journals; bill charges can be selected in receipts/payments and partially settled. Interest rules appear in Reports, posted charges export, and ledger charges use encrypted monthly shards plus immutable local-sync events. `test/interest_calculations_test.dart` covers calculations, posting, settlement, compounding, imported-history warning, and sync behavior; `test/scenario_storage_test.dart` verifies encrypted storage. Full suite: 71 passed; Dart analysis: no issues; Windows Release build succeeded. Interest journals do not calculate GST/TDS and the UI tells the user to review tax treatment. |
| Multi-currency accounting | Complete | Settings manages effective-dated exchange rates and syncs their history. Sales, purchases, returns, payments, and advances accept base or foreign currency; vouchers preserve native amounts/rates while stock, party balances, journals, cash/bank books, dues, and GST accounting stay in base currency. Payments settle base and foreign invoices across currencies; reports and PDFs show native plus base amounts. Verified by 13 FX tests, all 84 project tests, clean Flutter analysis, and a Windows Release build. |
| Foreign-exchange gain/loss accounting | Complete | Receipts, supplier payments, and advances recognize realized gains/losses in balanced journals. Open balances can be revalued at saved effective-dated rates; dated balances rebuild from payment/return history, and backdated revaluation restates later settlement and return journals, invoice carrying values, and contact balances. Returns reverse the remaining unrealized amount proportionally. Revaluations must be posted in date order; incomplete source histories are rejected instead of producing a guessed balance. Verified by 13 FX tests, the full 84-test suite, clean Flutter analysis, and a Windows Release build. |
| Bank reconciliation | Complete | Imports CSV/Excel statement rows with header mapping, strict date/amount validation, duplicate detection, batch/user metadata, and no automatic posting. Suggests exact amount/direction Bank-ledger matches near the statement date; the user confirms each match. Unmatched income/expense rows can create balanced journals; undo clears a match or removes the voucher created from that exact statement row. Statement rows export as a date-filtered report. Verified by 11 focused reconciliation tests, all 95 project tests, clean Flutter analysis, and a Windows Release build. The connected-banking, multiple-bank-account, and automatic-rule workflows are separately listed banking features and remain to be audited. |

## Audit coverage

Cheque printing is **Partial**. Supplier payments now capture a unique cheque
number, payee, and cheque date, with the payment posted to the Bank ledger.
Payments exposes print/reprint actions using the saved payment. Settings saves
paper size and field positions. Windows printing uses the generated PDF, with
explicit reprint confirmation and an audited count of accepted print jobs.
The sample PDF was rendered and visually checked. The focused suite also checks
the Bank ledger and the register's reprint callback. Final verification of the
latest print-area safeguards and Windows release build is in progress.
Physical printer alignment remains to be checked on the user's cheque stock.
Post-dated cheques and multiple bank accounts remain separate unfinished
checklist items.

This is an incremental tracker. Only the accounting features listed above have
been individually classified so far; the remaining items in the attached
385-item checklist still need item-level inspection before they receive a
status. The next accounting feature to audit is **Cheque printing**. Banking
automation items such as multiple bank accounts, connected banking, and
automatic matching also need their own item-level source and workflow audits.
