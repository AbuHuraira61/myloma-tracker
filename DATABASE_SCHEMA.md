# Schema v2
v1 business/product/party/document/line/movement/journal/audit; UUIDs, FK constraints, indexes, immutable documents. v2 migration adds document discount and tax amounts, draft (business+kind unique, JSON payload), reversal linkage (unique original and replacement), transactional outbox (unique document), and update/delete triggers for journal, line, movement, audit and reversal. Existing document tax/discount default to zero; outbox backfilled. Weighted-average cost computed from movement ledger. Legacy plaintext database. Role-based access remains pending.

## Schema v3
Immutable allocation(payment,invoice,amount) with composite primary key and foreign keys. Migration deterministically allocates legacy receipts and payments oldest invoice first. New payments allocate explicitly or automatically in the posting transaction. Invoice outstanding = posted total − paid at posting − allocated payments. Organization, party, invoice type and amount validated in the domain path.

## 0.7 compatibility
The mobile path uses SQLCipher and keeps schema version 3. Named held orders use draft.kind = held:<sale or purchase>:<document UUID>. Physical counts use one movement linked to a non-cash expense record with audit.action = stock_count. See BUSINESS_RULES.md for interpretation. Independent reporting should use the signed journal entries.

Quotation snapshots use draft.kind = quote:<reserved sale UUID>. An invoice with the same business and ID marks the quote invoiced. Restoring a backup also checks for missing audit entries and ensures the net inventory journal amount matches movement value per document.

## Schema 4
workspace(business,mode) stores a per-business home preference. Missing rows use Retail. service(product) marks non-stock sale items. Legacy products remain stock items. Added movement and audit document indexes. Backup includes both tables and rejects stock movements on service items. Earlier backup formats remain readable. Schema downgrade is unsupported.
