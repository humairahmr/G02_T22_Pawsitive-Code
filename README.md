# Blackbox Studio Booking App

![CI](https://github.com/humairahmr/G02_T22_Pawsitive-Code/actions/workflows/ci.yml/badge.svg)

A Flutter app for Blackbox Studio, a photography studio in Bintulu, Sarawak. Customers sign up, browse packages and book a session. The studio owner manages bookings, customers and reviews. Built by Group 22 (Pawsitive Code) for TMA3084.

## Supported devices

- Android 7.0 (API 24) or newer, set by `minSdk` in `android/app/build.gradle.kts`.
- iOS 15.0 or newer, set by `IPHONEOS_DEPLOYMENT_TARGET` in `ios/Runner.xcodeproj/project.pbxproj`.

These are the lowest versions the Firebase plugins (Auth, Firestore, Storage, AI Logic, App Check) support, so the older targets in the first SRS draft (API 21, iOS 12) can't be met. `test/platform_minimums_test.dart` fails if either setting drifts from these values.

## Prerequisites

- Git
- Flutter SDK compatible with Dart ^3.13.5
- Android Studio with Android SDK or Google Chrome
- Visual Studio Code with Flutter and Dart extensions
- Node.js and npm
- Firebase CLI (`npm install -g firebase-tools`)
- FlutterFire CLI (`dart pub global activate flutterfire_cli`)
- Authorised Firebase project access

Verify the development environment using the following commands.

```sh
flutter --version
flutter doctor -v
flutter devices
```

## Installation

Clone the repository and install the required dependencies.

```sh
git clone https://github.com/humairahmr/G02_T22_Pawsitive-Code.git
cd G02_T22_Pawsitive-Code
flutter pub get
```

## Firebase Setup

The application uses Firebase Authentication, Cloud Firestore,
Firebase Storage, Firebase AI Logic and Firebase App Check.

### 1. Authenticate Firebase CLI

Log in using an authorised Firebase account.

```sh
firebase login
firebase projects:list
```

### 2. Configure Firebase Services

1. Open the [Firebase Console](https://console.firebase.google.com/).
2. Select the authorised Firebase development or testing project.
3. Enable Email/Password authentication.
4. Configure Cloud Firestore and Firebase Storage.
5. Ensure the required security rules and indexes are configured.

### 3. Configure FlutterFire

Run the following command from the project root.

```sh
flutterfire configure --project=TEST_PROJECT_ID
```

Replace `TEST_PROJECT_ID` with the authorised Firebase project ID
and select the required platforms.

Verify the following configuration files.

| Platform | Configuration File |
|----------|-------------------|
| Flutter | `lib/firebase_options.dart` |
| Android | `android/app/google-services.json` |
| iOS | `ios/Runner/GoogleService-Info.plist` |

The repository already contains Firebase configuration files.
Ensure they reference the correct test project before running
the application.

### 4. Verify Firebase Integration

- Launch the application.
- Sign in using a test customer account.
- Verify that authentication succeeds.
- Confirm that photography packages are retrieved from Cloud Firestore.
- Check the debug console for Firebase initialisation errors.

Never commit private credentials, debug tokens or service account keys.

## AI (Gemini) Setup

The application uses Firebase AI Logic to provide AI-assisted
photography session date recommendations.

### 1. Client-Side AI Day Finder

1. Open the Firebase Console.
2. Select the authorised Firebase project.
3. Navigate to Firebase AI Logic.
4. Select Get Started.
5. Configure the Gemini Developer API provider.
6. Verify that the configured Gemini model is available.

The AI implementation is located in
`lib/core/ai/gemini_day_finder.dart`.

The Flutter application accesses Gemini through Firebase AI Logic.
Do not hardcode Gemini API keys in the Flutter source code.

### 2. Firebase App Check

For Android debug builds with App Check enforcement enabled,
obtain an authorised debug token from the project administrator.

Create a local `.env` file in the project root containing:

```text
APP_CHECK_DEBUG_TOKEN=YOUR_REGISTERED_DEBUG_TOKEN
```

Replace the placeholder with the registered debug token.
Never commit the `.env` file.

### 3. Cloud Functions AI Proxy (Optional)

The optional server-side AI proxy is located in `functions/`.

The authorised backend maintainer can configure it using:

```sh
cd functions
npm install
npm run build
firebase functions:secrets:set GEMINI_API_KEY --project TEST_PROJECT_ID
```

Enter the Gemini API key through the secure prompt.
Store credentials using Firebase Secret Manager.

Return to the project root.

```sh
cd ..
```

### 4. Verify Gemini AI Integration

1. Sign in using a test customer account.
2. Select a photography package.
3. Open the booking screen.
4. Navigate to the AI day finder.
5. Enter a preference such as "weekday morning".
6. Select Ask AI.
7. Verify that Gemini-generated recommendations are displayed.

Expected confirmation:

"Suggested by Gemini from the studio's open days"

If the AI service is unavailable or times out, the application
automatically falls back to local availability rules.

Local fallback suggestions alone do not confirm successful
Gemini integration.

## Run

Check the available devices.

```sh
flutter devices
```

### Run on Web

```sh
flutter run -d chrome
```

### Run on Android

Replace `DEVICE_ID` with the selected Android device ID.

```sh
flutter run -d DEVICE_ID
```

For Android debug builds requiring Firebase App Check:

```sh
flutter run -d DEVICE_ID --dart-define-from-file=.env
```

Use Android for service verification when App Check enforcement
is enabled.

## Test

    flutter analyze
    flutter test --coverage

## Troubleshooting

| Problem | Recommended Action |
|---------|--------------------|
| Flutter command unavailable | Verify the Flutter SDK PATH. |
| Firebase authentication fails | Check authentication settings and account access. |
| Firestore data unavailable | Verify project configuration and permissions. |
| Gemini recommendations unavailable | Check AI Logic configuration, quota and App Check. |
| FlutterFire command unavailable | Verify the Dart pub cache bin directory in PATH. |
| Device unavailable | Start an emulator or connect a test device. |

## Independent Setup Verification

An independent tester outside the development team should
follow this README using a clean development environment.

The setup is considered successful when:

- The application launches successfully.
- Firebase Authentication works.
- Cloud Firestore retrieves the expected test data.
- Gemini AI generates verified recommendations.
- The complete setup takes less than 60 minutes.

Record the setup duration, environment, verification results
and any difficulties encountered using the
[Independent Setup Checklist](docs/setup-checklist.md).