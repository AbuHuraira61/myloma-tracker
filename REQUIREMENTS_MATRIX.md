# Requirements matrix
Status is conservative; implemented means source exists, not verified.
| Brief section | Scope | Status | Source / verification |
|---|---|---|---|
| 1–6 | Platform, compact UI, business onboarding | In progress | main.dart, store.dart; local business only |
| 7–13 | Sales, purchases, parties, inventory, accounting, expenses | In progress | store.dart, money.dart, main.dart; basic cash/credit, ledger, payments; tests authored |
| 8 | POS | Not started | Basic sale entry is not full POS |
| 14–19 | Manufacturing, payroll, services, industries, custom fields, automation | Not started | No implementation |
| 20–22 | Reports, designer, localization | In progress | All-time trial balance/P&L, stock valuation, basic PDF; no designer/localization |
| 23 | Offline architecture | In progress | SQLite atomic posting; no auth/encryption/backup |
| 24–27 | Sync, B2B, identity, security | Not started | No networking or security protocol |
| 28–32 | Backup, hardware, reminders, intelligence, extensions | Not started | Platform printing only, not hardware verified |
| 33–36 | Architecture, database, transaction engine | In progress | Dart layers, SQLite v1, transactional journal/stock/audit |
| 37–39 | Performance, tests, errors | In progress | Tests authored; no benchmarks |
| 40–49 | Audit, acceptance, deliverables | In progress | Not production ready; build and integration verification pending |
