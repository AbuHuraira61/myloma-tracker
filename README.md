# Myeloma Tracker

A private-by-default, offline-first Android app built with Kotlin and Jetpack Compose for tracking CBC results, myeloma markers, treatment dates and longitudinal trends.

## Build
Open this repository in Android Studio, or run the **Android Debug APK** GitHub Actions workflow. The workflow uploads a debug APK as an artifact.

## Important clinical-data policy
The starter timeline contains only dates recovered from the project discussion. Historical laboratory values and injection doses are intentionally left blank until entered from the original reports. CBC trends are monitoring aids, not a measure of myeloma response on their own; use clinician-interpreted disease markers and imaging where appropriate.

## Data
Records are stored locally on the device using SharedPreferences. No account, server, analytics, or cloud sync is configured. Use the in-app JSON export to make backups.
