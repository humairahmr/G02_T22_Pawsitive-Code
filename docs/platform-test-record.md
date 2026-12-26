# Minimum platform test record (NF05, issue #95)

## Agreed minimum versions

| Platform | Minimum | Where it is set |
|---|---|---|
| Android | 7.0, API 24 | `minSdk` in `android/app/build.gradle.kts` |
| iOS | 15.0 | `IPHONEOS_DEPLOYMENT_TARGET` in `ios/Runner.xcodeproj/project.pbxproj` |

The first SRS draft listed Android API 21 and iOS 12. Those can't be met: the
Firebase plugins the app depends on (Auth, Firestore, Storage, AI Logic,
App Check) need at least API 24 and iOS 15.

The SRS is already submitted and can't be changed, so this is recorded as an
approved deviation from NF05: the app supports Android 7.0 (API 24) or newer
and iOS 15.0 or newer, because older versions can't run the Firebase services
the app is built on.

`test/platform_minimums_test.dart` fails if the build settings or the README
stop matching these values.

## Booking flow on each minimum version

Steps on each device:

1. Install the app (`flutter run --dart-define-from-file=.env` on the emulator or simulator).
2. Sign up or sign in as a customer.
3. Pick a package, choose a date and time, and fill in the details.
4. Pay by cash (or upload a receipt) and confirm.
5. Check the booking shows under My Bookings, and as pending in the admin view.

| Device | OS version | Date | Installed | Booking flow | Notes / evidence |
|---|---|---|---|---|---|
| Android emulator (Pixel, API 24) | Android 7.0 | | | | |
| iOS simulator (iPhone, iOS 15) | iOS 15.0 | | | | |
| Physical phone (R5CX31G8G1F) | | | | | |
