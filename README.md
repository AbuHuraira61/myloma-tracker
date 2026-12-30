# Bizentra
Offline-first business management application. Development implementation, **not production ready**.
Old MyLoma Tracker source retained on archive/myloma-tracker-2026-12-30.
## Current functionality
Password-unlocked SQLCipher database, local businesses, products/parties, cash/credit sales and purchases, exact currency, weighted average inventory, double-entry ledgers, expenses, invoice-level payment allocation, automatic drafts, held orders, SKU keyboard input, searchable paged history, stock counts, statement aging, invoice-level tax/discount, limited cash reversals, date-filtered reports and CSV, PDF print, password-encrypted backup/restore to an empty installation. No demo business data. Single operator only. Native encryption, build and runtime remain unverified.
## Build
Install Flutter 3.35.7, Android SDK and JDK 17.
```sh
flutter create --platforms=android,ios --project-name bizentra --org com.sophyxosoft --no-pub .
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk --debug
```
Before local Android builds disable android:allowBackup in AndroidManifest.xml, as the CI workflow does. CI generates platform projects, runs analysis/tests and builds an APK. iOS requires macOS and is not verified.
See REQUIREMENTS_MATRIX.md, PROJECT_PROGRESS.md, SECURITY.md and KNOWN_LIMITATIONS.md before use.
