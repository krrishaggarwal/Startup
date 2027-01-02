# Phase 2 implementation and acceptance report

Phase 2.1–2.7 implementation is merged into `codex/aangan-cloud`. The latest implementation merge is `e36a9b52cd849d2521b2e0b96801289fd47cae09` (PR #28). **No Phase 2 manual Windows acceptance has been reported.** The checks below are proposed, not recorded results. Phase 1 acceptance and deferrals remain as documented in [PHASE_1_REPORT.md](PHASE_1_REPORT.md).

## Original Phase 2 scope

| Requirement from `aangan_full_prompt.md` | Implemented evidence | Open limit |
| --- | --- | --- |
| Quotations: products, quantity, price, discounts, GST, validity and draft/sent/accepted/lost/expired lifecycle | Encrypted non-posting quotation register, GST calculations, validation, audit and status guards; PR #21 | Quotation records are local to the creating device; manual form acceptance unverified. |
| Quotation PDF with logo | A4 PDF with saved lines, tax split, totals and validity, using the encrypted business logo; PR #22 | Physical Windows PDF, logo and printer output unverified. |
| One-action WhatsApp share | Saves the PDF and opens WhatsApp with a prepared message on Windows; PR #23 | User must choose recipient, attach PDF and press Send. No app delivery confirmation; physical handoff unverified. |
| Accepted quotation to sales order exactly once, without posting | Idempotent conversion keeps source links and the accepted snapshot; PR #25 | Manual Windows retry and UI acceptance unverified. |
| Proforma invoices | Separate, clearly labelled non-posting register and PDF with items, discounts, GST, totals and validity; PR #26 | Local-only records; physical PDF/UI acceptance unverified. |
| Price lists and customer-specific pricing | Dated lists and rates, precedence of customer rate then assigned list then product default, source labels and authorized overrides; PR #27 | Rules and assignments are local-only. Physical pricing workflow unverified. |
| CRM leads, contacts, notes, history, follow-ups, lost reasons, inactive customers and suggested next action | Existing People records extended with prospect lifecycle, in-place customer conversion, notes/interactions, overdue follow-ups, filters and offline suggestions; PR #28 | Physical Windows CRM acceptance unverified. Concurrent contact edits retain existing sync conflict behavior. |

The quotation, conversion and proforma workflows do not post ledgers, move stock or create dues. Saved document amounts remain snapshots when pricing rules change. CRM conversion reuses the contact ID and does not create an invoice, journal, stock movement or balance.

## Merged implementation and prior progress pull requests

| PR | Scope | Local automated tests | Exact-head Windows CI run |
| --- | --- | ---: | --- |
| [#21](https://github.com/krrishaggarwal/Startup/pull/21) | 2.1 quotation register | 151 passed | [53170165238](https://github.com/krrishaggarwal/Startup/actions/runs/53170165238) passed |
| [#22](https://github.com/krrishaggarwal/Startup/pull/22) | 2.2 branded PDF | 155 passed | [53270112451](https://github.com/krrishaggarwal/Startup/actions/runs/53270112451) passed |
| [#23](https://github.com/krrishaggarwal/Startup/pull/23) | 2.3 WhatsApp handoff | 157 passed | [53271163574](https://github.com/krrishaggarwal/Startup/actions/runs/53271163574) passed |
| [#24](https://github.com/krrishaggarwal/Startup/pull/24) | 2.1–2.3 progress record | Unchanged source; 157-test evidence from #23 | [53271945321](https://github.com/krrishaggarwal/Startup/actions/runs/53271945321) passed |
| [#25](https://github.com/krrishaggarwal/Startup/pull/25) | 2.4 quotation conversion | 161 passed | [53273892337](https://github.com/krrishaggarwal/Startup/actions/runs/53273892337) passed |
| [#26](https://github.com/krrishaggarwal/Startup/pull/26) | 2.5 proforma | 165 passed | [53275165646](https://github.com/krrishaggarwal/Startup/actions/runs/53275165646) passed |
| [#27](https://github.com/krrishaggarwal/Startup/pull/27) | 2.6 pricing | 172 passed | [53312587808](https://github.com/krrishaggarwal/Startup/actions/runs/53312587808) passed |
| [#28](https://github.com/krrishaggarwal/Startup/pull/28) | 2.7 CRM | 181 passed | [53347248098](https://github.com/krrishaggarwal/Startup/actions/runs/53347248098) passed |

The final Phase 2.7 local `flutter analyze` was clean and all 181 automated tests passed. The PR #28 Windows run completed analysis, tests, Portable checks, release build, compiled application startup and release artifact upload. Earlier listed Windows runs completed successfully. Automated checks do not establish physical printer, WhatsApp or multi-device behavior.

## Manual Windows acceptance checklist — not yet performed in this record

Use a test workspace and synthetic contacts/products. Record the Windows version, app build, steps, expected and actual results, and any screenshots or exported files before marking a check passed.

- [ ] Create a quotation with multiple products, discount, GST and validity; verify line tax and total, status changes, restart persistence, and no stock, journal or due change.
- [ ] Configure a business logo; save and visually inspect an A4 quotation PDF for branding, customer, validity, lines, tax and total. Print a copy if a physical printer is available.
- [ ] Use Share via WhatsApp: verify the saved PDF and prepared message, then record the manual recipient selection, PDF attachment and Send steps. Do not record delivery unless externally confirmed.
- [ ] Accept a quotation and convert it twice. Verify one linked sales order, unchanged accepted offer amounts, and no invoice, journal, stock or due change.
- [ ] Create, revise and export a proforma. Verify its non-tax-invoice label, totals, restart persistence and no posting or stock effect.
- [ ] Set a dated customer rate and assigned price list. Verify precedence, date boundaries, visible source, manual override and unchanged previously saved document totals. Check the on-screen local-only warning before using a second device.
- [ ] Create a prospect, add notes/calls and a follow-up, verify overdue and inactive-customer suggestions, search/filter and restart persistence. Record a lost reason; convert another prospect and verify the same contact identity with no duplicate or accounting effect.
- [ ] Sign in with a contact-viewing role without edit/report permission. Verify CRM edit actions and profile financial amounts are hidden. Verify authorized contact editors can save changes.

## Deferred or unverified work

- Quotation and proforma records, plus price lists, customer rates and list assignments, remain local to one device. A compatible paired-device sync design requires separate approval. No sync protocol was changed in Phase 2.
- Existing contact sync supports the CRM fields but concurrent edits retain the current conflict behavior. A two-device physical conflict walkthrough has not been performed.
- PDF rendering and Windows release startup are automated; physical logo selection, printer output and full UI workflows have not been accepted manually.
- WhatsApp attachment, send and delivery are manual or externally evidenced steps. Aangan does not claim quotation delivery.
- Phase 1 physical-device and accounting-policy deferrals remain open in [PHASE_1_REPORT.md](PHASE_1_REPORT.md). No new accounting policy, migration, dependency upgrade, paid integration or external AI service was introduced.

No critical implementation blocker was recorded for the approved Phase 2 scope. Manual acceptance and separately authorized sync work remain open. Phase 3 has not started.
