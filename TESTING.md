# Verification

Linux host, Flutter 3.35.7, Dart 3.9.2, SQLite FFI. Dart analysis reported no issues. The local suite of 24 tests passed serially. New widget tests for a 320 × 640 workspace and repeated SKU input passed separately after fixing metric overflow. These tests include simulated input only. The host SDK does not exercise native SQLCipher, platform file selection or printing.

Install libsqlite3-dev on Linux. From the project root run flutter pub get, flutter analyze and flutter test -j 1. Use the Android workflow for platform generation and build. With an Android device attached run flutter test integration_test/encryption_test.dart. Confirm wrong-password rejection, lock on resume, migration of a legacy fixture, restore to empty storage, preservation of balances, and removal of the old plaintext copy after independent backup verification. iOS needs a Mac. Benchmarks, real scanner tests and hardware printing are outstanding.
