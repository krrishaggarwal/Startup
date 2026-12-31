# Aangan: Full Improvement and Build Prompt

You are improving and continuing **Aangan**, an existing Flutter/Dart business management and accounting app for Windows. Do not rebuild it. This file lists the full scope, but you must build **one task at a time**.

## 1. First session
1. Read `README.md`, `TALLY_FEATURE_PROGRESS.md`, `pubspec.yaml` and `lib/`.
2. Run `flutter analyze` and `flutter test`; record the results.
3. Create or update `FEATURE_TRACKER.md`. Mark every feature below **Complete, Partial, Missing or Unverified**, with evidence. Do not duplicate existing features.
4. Report back, propose the first task and wait for approval. Change no app code yet.

## 2. Plugins
- **Superpowers:** lead the workflow: clarify, plan, test first, debug at the root cause, review, verify before saying "done". Use one plan per task, not the whole file.
- **Dart & Flutter:** use it for analysis, tests, runtime errors, widget checks and current Dart/Flutter guidance. Do not upgrade packages or change architecture without approval.
- **Ponytail:** keep code simple. Never remove validation, permissions, audit history, error handling or tests.
- **UI/UX Pro Max:** set one Flutter design system once, and reuse it.
- **Impeccable:** critique changed screens. Ignore web-only advice.
- **Hallmark:** only for a marketing website, not the app.
- **Humanizer:** only for user-facing text and help guides.

## 3. Rules
- Windows desktop; core features work offline. Local AI calls no external AI service.
- One company with multiple branches, departments and GST registrations. No multi-company books.
- Keep the existing encrypted storage, roles, audit, sync and migration patterns.
- Never lose or silently change user data.
- Accounts, stock and dues must always agree. Correct posted records through proper documents.
- Do not claim GST filing, message delivery or connected services work without verification. Never claim to replace a CA's audit or signature.
- External services need the user's credentials. Never put secrets in code.
- When touching a screen in `main.dart`, move it to `lib/ui/` if safe.

## 4. Phases

### Phase 1: Make the existing app reliable
- Test sales, purchases, part payments, returns, cancellations, expenses, restart, backup and restore. Fix failures first.
- Simplify navigation and common tasks for newcomers: clear labels, inline errors, keyboard use, global search, useful empty states.

### Phase 2: Quotations and CRM
- Quotations: select products, quantity, price, discount, GST, validity; PDF with logo; one-action WhatsApp share (state any manual step); draft/sent/accepted/lost/expired; convert once to a sales order. No stock or ledger effect.
- Proforma invoices, price lists and customer-specific prices.
- CRM: leads, contacts, notes, history, follow-up dates, lost reasons, inactive customers, suggested next action.

### Phase 3: Collections and reminders
- Overdue customers (debtors), ageing, promised payment dates, one-click reminders, scheduled reminders.
- Supplier (creditor) payment due alerts.
- One-click low-stock alerts and reorder suggestions.
- Editable WhatsApp templates (approved templates where the service requires them), message history, delivery status only when confirmed.

### Phase 4: Orders, factory and dispatch
- Owner enters product, quantity and due date to create a production order.
- Check finished stock and raw materials.
- Task lists for foremen and helpers: assignee, priority, due date, status, delay alerts. Hide financial data from workers.
- Bills of materials, production entries, consumption, wastage, by-products, job work, costing.
- Delivery notes, receipt notes, dispatch tracking.
- At dispatch, prepare invoice or challan and e-way bill details.
- Ask before adding phone access for workers; the current scope is Windows only.

### Phase 5: Dashboard, analytics and AI
- Sales, purchases, receivables, payables, cash, bank, profit, trends, cash flow forecast, top and slow products, customer profitability, customizable dashboard.
- Offline assistant: answer business questions, explain changes, suggest follow-ups and reorders. Show figures and date range, respect permissions, stay read-only.

### Phase 6: Accounting, stock, banking and CA-support
- All voucher types including contra; year-end carry forward; cash, bank and day books; cash and funds flow.
- Batches, expiry, godowns, transfers, compound units, stock verification, FIFO and standard costing.
- Multiple bank accounts, reconciliation, post-dated cheques, UPI QR, payment links, payment advice.
- CA review pack: ledgers, exceptions, missing documents, mismatches, audit trail, exports.

### Phase 7: GST, tax and payroll
- Validate GSTR-1, GSTR-3B and GSTR-2A/2B workflows; composition scheme; ITC; reverse charge; SEZ, export and e-commerce cases.
- E-invoice and e-way bill submission, cancellation and status through authorised providers; IMS where supported.
- TDS, TCS and related reports and certificates.
- Employees, attendance, leave, overtime, salaries, payslips, advances, PF, ESI, Professional Tax.
- Verify current official rules before coding, and list items needing accountant review.

### Phase 8: Sync, data, connections and release
- Multi-device sync with roles, paired devices, offline changes and conflict review; test on two PCs.
- Excel, CSV, XML, JSON and Tally import with preview and reconciliation; exports.
- Encrypted manual, automatic and scheduled backups; installed and portable modes.
- Email sharing, connected banking, optional connected backup and browser report access.
- A4, thermal and cheque printing; Windows installer and upgrade testing.

## 5. For every task
1. State the plan, files and risks, then wait for approval.
2. Build only that task.
3. Add tests with expected figures.
4. Run analysis, tests and a Windows release build where possible.
5. Review the changes for bugs.
6. Update the tracker and README. Say what remains unverified.
