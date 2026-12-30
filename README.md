# Bizentra
Offline-first business management application. Initial implementation, **not production ready**.
The previous MyLoma Tracker code is preserved on archive/myloma-tracker-2026-12-30.

## Current functionality
Create/switch local businesses; add products and customer/supplier parties; post cash or credit sales and purchases with integer quantities and two-decimal currency; record expenses and receipts/payments against party-level outstanding balances; view stock, balances, recent transactions, trial balance and all-time profit/loss; print transaction PDFs through platform printing. No demo business data. Single local operator only.

## Additional local operations
Manual draft save/resume, sale discount and single exclusive tax, cash-sale/expense reversal, product/party edits and password-encrypted backup export/restore to an empty installation. The live database is not encrypted. All functionality awaits CI verification.

## Build
Install Flutter 3.35.7, Android SDK and JDK 17.
    flutter create --platforms=android,ios --project-name bizentra --org com.sophyxosoft --no-pub .
    flutter pub get
    flutter analyze
    flutter test
    flutter run
    flutter build apk --debug
CI generates platform projects, runs analysis/tests and builds an APK. iOS requires macOS and is not verified.
See REQUIREMENTS_MATRIX.md, PROJECT_PROGRESS.md and KNOWN_LIMITATIONS.md before use.
