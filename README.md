# Blackbox Studio Booking App

![CI](https://github.com/humairahmr/G02_T22_Pawsitive-Code/actions/workflows/ci.yml/badge.svg)

A Flutter app for Blackbox Studio, a photography studio in Bintulu, Sarawak. Customers sign up, browse packages and book a session. The studio owner manages bookings, customers and reviews. Built by Group 22 (Pawsitive Code) for TMA3084.

## Prerequisites

- Flutter SDK (Dart 3.x)
- Node.js 20+ (for Firebase Cloud Functions)
- Firebase CLI (`npm install -g firebase-tools`)
- FlutterFire CLI (`dart pub global activate flutterfire_cli`)

## Firebase Setup

1. Create or select a Firebase project in the Firebase Console (`<YOUR_FIREBASE_PROJECT_ID>`).
2. Enable **Authentication** (Email/Password), **Cloud Firestore**, and **Cloud Storage**.
3. Configure FlutterFire from the repository root:
   ```sh
   flutterfire configure --project=<YOUR_FIREBASE_PROJECT_ID>
   ```
   This generates `lib/firebase_options.dart` and platform config files (`android/app/google-services.json`, `ios/Runner/GoogleServiceInfo.plist`).
4. Deploy Firestore rules and indexes if needed:
   ```sh
   firebase deploy --only firestore:rules,firestore:indexes,storage
   ```

## AI (Gemini) Setup

1. **Client-side AI Day Finder (`firebase_ai`):**
   - In the Firebase Console, enable **Firebase AI Logic** (Gemini Developer API) for `<YOUR_FIREBASE_PROJECT_ID>`.
   - If the AI service is unreachable or times out, the app automatically falls back to deterministic local availability rules.
2. **Cloud Functions AI Proxy (`functions/`):**
   ```sh
   cd functions
   npm install
   firebase functions:secrets:set GEMINI_API_KEY
   ```
   When prompted, paste your Gemini API key (`<YOUR_GEMINI_API_KEY>`). Never commit real API keys, tokens, or service account credentials.
   ```sh
   npm run build
   firebase deploy --only functions
   ```

## Run

    flutter pub get
    flutter run -d chrome

## Test

    flutter analyze
    flutter test --coverage
