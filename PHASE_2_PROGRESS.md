# Phase 2 progress

## Phase 2.1 — quotation creation and management

Branch: `codex/phase-2-1-quotations`, based on Phase 1 closure `dc2f76d`. Approved tasks in this session are 2.1–2.3 only, sequentially. Phase 1 deferrals remain in `PHASE_1_REPORT.md`.

Plan: add a distinct optional `quotations` list within the existing encrypted workspace document, a pure domain service using the established GST preview, and a sales-permission-checked entry/register UI. Test fixed GST totals, validation, lifecycle, no stock/dues/journal effects, audit, and encrypted reopen before implementing. Do not change encryption, database format version, dependencies or sync protocol. Existing sync behavior remains intact; quotation replication across peers is deferred pending a separately approved compatible design. After focused tests, run Flutter analysis, all tests and Windows CI, review and merge a dedicated PR. Then begin 2.2.

The user's current task numbering supersedes the older tracker: 2.2 is quotation PDF, 2.3 is WhatsApp sharing. The original conversion, proforma, pricing and CRM requirements remain preserved as 2.4–2.7 and are not approved for implementation.

The first three domain regressions failed for the missing service, then passed after implementation. Six focused domain/widget tests now pass, including ₹212.40 in-state GST, ₹32.40 interstate IGST, multi-line offers without stock, draft editing/status validation, retained invalid form input, permission-gated actions, audit, encrypted reopen and isolated backup restore. Quotations are an optional root list in the current encrypted document, with no storage-version change or migration. Catalog deletion guards now retain products and customers referenced by quotations. A shared snapshot-save guard prevents an in-flight save from repopulating a locked workspace. Local analysis is clean. Full regression, Windows CI, review and merge are next.

The first full run loaded the common-action widget test while its source was being edited and failed that new assertion; an isolated rerun passed. The clean full rerun found no analysis issues and passed all 151 tests. The existing sync verifier also passed. The quote collection remains local-only and the UI discloses that limit. Review found no accounting entries, stock movements, dues, schema-version, encryption or dependency changes. Next commit the final code/docs checkpoint, create the 2.1 PR, verify exact Windows CI and mergeability, then merge only if all gates pass.

Phase 2.1 is [PR #21](https://github.com/krrishaggarwal/Startup/pull/21), targeting codex/aangan-cloud. The pushed implementation is the current checkpoint. Verify the final PR head's Windows analysis, all tests, release build, startup and artifact upload, plus review and merge state, before integration. Then fetch the merged branch and begin 2.2 PDF rendering only.

## Phase 2.1 merge and Phase 2.2 checkpoint

PR #21 merged into `codex/aangan-cloud` at `84433443ae8c9e2ca266a51276a14889540641fe` after checking the unchanged head `b8cf044750d31f930a0fdcd843e40d26059a9ddd`, passing Windows CI run 53170165238 (analysis, 151 tests, release, startup and artifact), review state and mergeability. No Phase 2.1 implementation was repeated.

Phase 2.2 branch: `codex/phase-2-2-quotation-pdf`. Plan: render a distinct quotation A4 PDF from the saved non-posting offer, offer optional encrypted-profile logo, and reuse file picker/portable output gate and print dialog. Focused tests verify exact ₹180 taxable, ₹16.20 each CGST/SGST, ₹32.40 tax, ₹212.40 total, validity and notes in extracted PDF text; no posting effects, malformed-logo rejection and export permission in UI. Focused tests and analysis pass. Next: full regression, security/data review, tracker status, PR, Windows CI/release and conditional merge; then begin approved 2.3.

Local analysis and the initial full suite passed (154 tests). A separate configured-logo PDF regression was then added and requires a final full rerun. Review found no changes to accounting postings, schema version, encryption, dependencies or sync protocol. PDF files contain customer and pricing data, so export remains gated by both sales and export permissions and the existing portable output guard. Current profile logo/address/phone are applied at export time; historical offer values come from the saved quotation snapshot. Manual Windows logo selection, PDF layout and printing have not been observed yet.

Final local analysis is clean and all 155 tests pass after the logo regression. Next: commit/push, open 2.2 PR, verify exact-head Windows CI/release and mergeability, conditionally merge, then start 2.3. No manual Windows PDF/print walkthrough has been claimed.

## Phase 2.2 merge and Phase 2.3 checkpoint

PR #22 merged into `codex/aangan-cloud` at `50ca18e68d6cafc09f858813cb48574f8d7516a5`. Exact head `94c0357b0fe17bf8a2f07e1bdff862b59fe98b1f` passed Windows CI run 53270112451: analysis, all tests, Portable checks, release build, compiled startup and artifact upload. Review state was clear and GitHub reported a clean merge. Manual Windows visual/print acceptance remains unverified.

Phase 2.3 branch: `codex/phase-2-3-quotation-whatsapp`, based on that merge. Plan: reuse quotation PDF export and safe file path, build a fixed HTTPS WhatsApp message link from the saved offer, and open it on Windows after PDF save. The user selects the recipient, attaches the saved PDF, and presses Send. No API credentials, paid service, automatic delivery claim or quotation status change. Other platforms receive manual instructions. Focused URI and permission/UI tests precede full regression and exact-head Windows CI. Stop after conditional 2.3 merge.

The saved-PDF helper now returns the exact quotation snapshot used for rendering, so a revision during the save dialog cannot leave the prepared message with different totals. Local analysis and all 157 tests pass. Review found no new external service, credential, delivery assertion, posting, stock movement, schema, encryption, dependency or sync change. Next: commit/push 2.3, open focused PR, verify exact-head Windows CI/release and clean review/merge state, conditionally merge, and stop. Manual WhatsApp attachment and sending are expressly required and remain unverified.

## Approved session closure

PR #23 merged into `codex/aangan-cloud` at `2ab6cc92d12a479ba51dedbe892f4dc81ea548b6`. Its exact head `fc46d68bea3016bf5024c5d68f6b9b01c156584f` passed Windows CI run 53271163574: analysis, tests, Portable checks, release build, compiled startup and artifact upload. GitHub reported a clean merge and no review findings. The checkout was refreshed from the remote branch. Phase 2.1, 2.2 and 2.3 are integrated; Phase 2.1 remains Partial for local-only quotation sync. Physical Windows PDF/print and WhatsApp handoff were not manually verified in this session. Sending and delivery are user actions without app evidence. Phase 1 deferrals remain unchanged.

No critical blocker remains for the approved scope. Next recommended work: obtain separate approval for Phase 2.4 conversion, or collect optional manual acceptance for the unverified PDF/WhatsApp workflows. Do not begin Phase 2.4 or Phase 3 under this authorization.

## Phase 2.4 — accepted quotation to sales order

New approval covers 2.4 and 2.5 only; prior stop boundary is superseded for those tasks. Branch `codex/phase-2-4-quote-order` starts from remote `dbfd77d` with a clean checkout. Plan: reuse `createOrder`, preserve the accepted quotation snapshot and bidirectional source links in one encrypted snapshot, make retries idempotent, reject changed GST totals, and expose a sales-permitted action. Focused tests first verified the missing conversion, then exact ₹180 taxable, ₹20 discount, ₹16.20 each CGST/SGST, ₹212.40 total, no posting, audit, retry, encrypted reopen and invalid-state rejection. Focused tests and analysis pass. Full regression, review, Windows CI/release, PR and conditional merge remain. Next task after integration: approved 2.5 proforma invoices. Preserve Phase 1 deferrals and local-only quotation sync.

Final local `flutter analyze` is clean and all 161 tests pass. Review found no new invoice, ledger, dues, stock, schema-version, encryption or dependency changes. The accepted snapshot and both source links are saved together; a retry returns the existing order without another audit entry. Current GST differences reject conversion, preserving the accepted figures. Next: exact-head Windows CI/release and merge, then 2.5. Manual Windows conversion walkthrough remains unverified.

PR #25 merged into `codex/aangan-cloud` at `98e668ff00a30bd31fec7fd45324820a250e1622`. Exact head `b4d12d15448394727df392ed782119873bcbd18e` passed Windows CI run 53273892337: analysis, tests, Portable checks, release build, startup and artifact. GitHub reported a clean merge and no review findings.

## Phase 2.5 — proforma invoices

Branch `codex/phase-2-5-proforma` starts from the 2.4 merge. Plan: use the established quotation input editor and GST snapshot service for a separate optional encrypted `proformas` collection, add a sales-permitted register and export-permitted PDF action, and label output unmistakably as a non-posting proforma. The initial focused tests failed for the absent service; domain/PDF and widget tests now pass. Expected synthetic figures are ₹180 taxable after ₹20 discount, ₹16.20 each CGST/SGST, ₹32.40 tax and ₹212.40 total. Tests verify validation, revision, no stock/dues/journals, audit, encrypted reopen, PDF text and permission-gated actions. Proformas are local-only; no sync protocol, schema version, encryption or dependency change. Next: full regression, review, exact-head Windows CI, conditional merge, then stop. Manual Windows UI/PDF acceptance remains unverified.

Final local `flutter analyze` is clean and all 165 tests pass. Review found no new invoice, ledger, stock, dues, migration, encryption, dependency or sync-protocol path. Product and customer deletion guards now retain records referenced by proformas. Exact-head Windows CI/release and mergeability are the remaining gates. The approved stop boundary is after 2.5; Phase 2.6, 2.7 and Phase 3 remain unapproved.

PR #26 merged into `codex/aangan-cloud` at `6cc0e919ed1ecb48056dce6d146a744a562ed81d`. Its exact head `a0f8c1082991299acb20e47b1a9d3067dd91937b` passed Windows CI run 53275165646, including analysis, tests, Portable checks, release build, startup and artifact upload. No review findings or merge conflict were recorded.

## Phase 2.6 — pricing checkpoint

New approval covers Phase 2.6 and 2.7. Branch `codex/phase-2-6-pricing` begins from clean remote `6cc0e91`. Plan: add dated reusable lists and dated customer rates in optional encrypted workspace collections, resolve customer rate before assigned list before product default with deterministic ties, and reuse that resolver in quotation, proforma, order and sale entry. Existing saved documents keep their captured prices. Manual overrides remain available to sales-permitted users with visible source labels. Test policy, validity, overrides, audit, encrypted reopen and no retroactive changes before full regression and Windows CI. Then merge a focused PR and start 2.7. Phase 1 deferrals and local-only quotation/proforma sync remain.

Implementation complete on the task branch: dated reusable lists, customer rates and assignments; automatic source-labelled prices in quotation, proforma, sales-order and sale entry; manual overrides; persistence/audit and deletion guards. Tests cover precedence, date boundaries, invalid/overlapping rules, permissions, saved snapshots, encrypted reopen, and an exact ₹188.80 credit-sale reconciliation. Final local `flutter analyze` is clean and all 172 tests pass. Review found no ledger, stock, dues, encryption, dependency, schema or sync-protocol change from pricing itself. Pricing configuration remains device-local pending a separately approved compatible sync plan. Windows CI/release and merge are the remaining gates.

PR #27 merged into `codex/aangan-cloud` at `1aacebed4fd581df90b15501e0a614652d07d5fd`. Its exact head `acb42ac55841939a7d99528f79fc19600a529f3a` passed Windows CI run 53312587808: analysis, tests, Portable checks, release build, compiled startup and artifact upload. No review findings or conflict were recorded.

## Phase 2.7 — CRM checkpoint

Branch `codex/phase-2-7-crm` starts from the verified Phase 2.6 merge. Plan: extend People contacts with a prospect/lead lifecycle, notes, interaction history and follow-up dates; convert a prospect to a customer in place, avoiding duplicate contact IDs and books; reuse existing contact transaction history and offline inactive-customer insight for suggested actions. Add search/filter, permission and validation tests, audit and encrypted reopen checks, then full regression and exact-head Windows CI before merging. Preserve Phase 1 deferrals and Phase 2 local-only configuration limits.

Implementation uses the existing contact identity and contact history. New prospects, lead status and lost reasons, notes/interactions, follow-up dates, duplicate checks, offline suggestions and People search/filter are in place. Contact-edit permission gates mutations; notes and status changes enter the existing audit and encrypted save/sync path. A converted prospect retains its ID and creates no invoice, journal, stock movement or due. Focused tests cover validation, duplicate prevention, in-place conversion, accounting isolation, overdue and future follow-ups, inactive customer actions, UI permission gating and encrypted reopen. Local full regression, review, Windows CI/release and merge are next. Physical Windows CRM acceptance is unverified.

Review tightened same-name conversion blocking when a prospect has no phone, made CRM saves single-flight with visible storage failure handling, and gated profile balances and transaction amounts by report permission. The first complete run passed 179 tests; a second passed 180 after duplicate-identity and security changes. These were sequential source checkpoints, not final-commit evidence.

Final Phase 2.7 source passed clean `flutter analyze` and all 181 tests. The review found no new invoice, journal, stock, dues, dependency, schema, encryption or sync-protocol path. Existing contact sync behavior remains, including its concurrent-edit limitations. Exact-head Windows CI/release, PR merge and a final Phase 2 report with manual Windows acceptance checklist are next. No Phase 2.7 physical-device acceptance has been reported.
