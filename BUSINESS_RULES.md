# Posting rules

Amounts use two decimal places and quantities are whole units. A discount reduces the taxable subtotal. Tax is exclusive and rounded half up. For purchases multiply cumulative gross cost by net subtotal, divide by gross subtotal with integer truncation, and subtract the previous cumulative result. This apportions all discounted cost exactly, excluding input tax.

Full cash sale, expense or eligible purchase reversals copy line snapshots and negate movement and ledger entries in a linked document. A purchase with later movements for any involved product cannot be reversed. Credit documents and settlements cannot be reversed. Correct a physical count through a new count.

Opening inventory credits opening equity. Gains credit expenses and losses debit expenses at weighted cost. A zero-value adjustment is rejected. Stock counts reuse the schema v3 expense record with a movement and stock_count audit event. Its paid field closes the record without posting cash. External readers must distinguish this case.

Active drafts are unique per business and transaction type. Holding a cart moves its draft to a separate key without posting. Resuming fails if an active draft exists. Stock is checked on posting. Aging uses invoice age, not contractual overdue dates. Tax and local compliance remain unverified.
