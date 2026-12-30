# Requirements matrix
Partial local verification only. See TESTING.md.
| Brief | Scope | Status | Evidence / remaining |
|---|---|---|---|
| 1–6 | Platform, onboarding, compact UI | In progress | Local business/switching and password gate, adaptive navigation and searchable invoice products; local layout profiles, no branch access control |
| 7–13 | Sales, purchases, parties, stock, accounting, expenses | In progress | Cash/credit posting, weighted average, exact discount/tax, automatic and manual invoice drafts, scoped editing, held carts, exact SKU entry, history paging, count adjustments, cash-sale/eligible purchase/expense reversal, invoice payment allocations; quotations, journal detail, ledger balances. Cash POS, service sales and operations added. Returns and advanced POS pending |
| 14–19 | Manufacturing, payroll, service, industry, customization, automation | Partial | Service billing only. No service scheduling, payroll or manufacturing |
| 20–22 | Reports, designer, localization | In progress | Trial balance/P&L, stock valuation, date range grouping, statement aging, CSV and PDF; no custom designer/localization |
| 23 | Offline architecture | In progress | SQLCipher password-unlocked local database, atomic posting, ledger, outbox, encrypted backups; native verification pending |
| 24–27 | Sync, B2B, identity, security | In progress | Local password unlock, encrypted storage, outbox; no actual sync, transport, signed device identity or RBAC |
| 28–32 | Backup, hardware, reminders, intelligence, extensions | In progress | Encrypted manual backup and empty-device restore; hardware unverified; no automatic backup/reminders/intelligence |
| 33–36 | Architecture, database, transaction engine | In progress | Schema v4 and migrations, integer money, journals, stock movements, reversal linkage, allocations |
| 37–39 | Performance, tests, errors | In progress | 42 host tests passed, CI status unknown, no benchmarks |
| 40–49 | Audit, acceptance, deliverables | In progress | ARM64 debug APK built and signature checked. Device execution pending; no production readiness |
