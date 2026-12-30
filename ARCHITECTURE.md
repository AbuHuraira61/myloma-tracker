# Bizentra architecture

Flutter 3.35.7, Dart 3.9 and SQLite. No server is required for the local workflows.

* lib/main.dart owns application lifecycle, lock and theme.
* lib/features/access and backup own password entry, migration and backup screens.
* lib/features/workspace owns adaptive navigation, master-data forms and document viewing.
* lib/features/trading owns sales and purchases, SKU selection, active drafts, held orders and paged history.
* lib/features/payments owns settlement selection. lib/features/parties owns statements and aging.
* lib/features/inventory owns stock counts, stock movement history and count postings.
* lib/features/reports owns the report query, grouping, filtering and export.
* lib/shared contains form controls and formatting. lib/ui exports preserve previous import paths.
* lib/domain/money.dart owns minor-unit accounting rules. lib/data contains SQLCipher access, migrations, backup validation and shared posting transactions.

Keep a single transaction boundary for ledger and inventory. Held orders stay outside the ledger. Tests use SQLite FFI on Linux, which cannot verify mobile SQLCipher. A Rust boundary, multi-user authorization and synchronization are outstanding.

Quotations are stored in lib/features/quotations. Each quotation preserves a catalog snapshot and reserves one document ID, so conversion never posts by itself. lib/features/accounting provides paged ledger history and the business-scoped document journal. Signed accounting effects come from journal rows including reversal entries.

## 0.8
lib/features/workspace/workbench.dart registers tasks and layout priorities. The selected mode belongs to one local business. lib/features/pos manages the cash cart and receipt. Checkout uses Store.postInvoice with clearDraft false. lib/features/operations reads the daily ledger, outstanding invoices and local business comparison. Inventory catalog entry creates goods and opening stock in one transaction. Services share catalog identity and invoice lines but never enter inventory costing.
