# Requirements matrix
Implemented source is not verified. Detailed section requirements remain in the supplied master brief.
| Brief | Scope | Status | Evidence / remaining |
|---|---|---|---|
| 1–6 | Platform, onboarding, compact UI | In progress | Local business/switching, adaptive navigation; no profiles/branch isolation/access control |
| 7–13 | Sales, purchases, parties, stock, accounting, expenses | In progress | Cash/credit posting, weighted average, exact discount/tax, manual drafts, scoped editing, cash-sale/expense reversal; explicit and FIFO invoice payment allocations; no advanced documents/POS |
| 14–19 | Manufacturing, payroll, service, industry, customization, automation | Not started | No implementation |
| 20–22 | Reports, document design, localization | In progress | Trial balance/P&L, stock valuation, basic PDF; no custom designer or localization |
| 23 | Offline architecture | In progress | SQLite atomic posting, immutable ledger, local outbox; encrypted manual backups; no local identity/live encryption |
| 24–27 | Sync, B2B, identity, security | In progress | Transactional outbox only; no actual sync, transport, signatures or authentication |
| 28–32 | Backup, hardware, reminders, intelligence, extensions | In progress | Encrypted local backup and atomic empty-device restore; platform printing only, hardware unverified; no automatic backup/reminders/intelligence |
| 33–36 | Architecture, database, transaction engine | In progress | Schema v2 and migration, integer money, journals, stock movements and reversal linkage |
| 37–39 | Performance, tests, errors | In progress | Tests authored; actual CI pending, no benchmarks |
| 40–49 | Audit, acceptance, deliverables | In progress | Android build queued; no production readiness |
