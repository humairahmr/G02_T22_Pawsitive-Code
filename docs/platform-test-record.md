# Minimum platform test record (NF05, issue #95)

## Agreed minimum versions

| Platform | Minimum | Where it is set |
|---|---|---|
| Android | 7.0, API 24 | `minSdk` in `android/app/build.gradle.kts` |
| iOS | 15.0 | `IPHONEOS_DEPLOYMENT_TARGET` in `ios/Runner.xcodeproj/project.pbxproj` |

The SRS (NFR-05 and Table 7) still lists Android API 21 and iOS 12. Those
can't be met: the Firebase plugins the app depends on (Auth, Firestore,
Storage, AI Logic, App Check) need at least API 24 and iOS 15.

## SRS change status

| Step (SRS section 4.4) | Status |
|---|---|
| Change request raised with the `change-request` label | Pending (link the issue here) |
| Approved by the Product Owner | Pending |
| Approved by the client | Pending |
| SRS updated: NFR-05, Table 7 and Revision History (v3.1) | Pending |

Until all four are done, API 24 / iOS 15 is a proposed change to NFR-05,
not an approved one.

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
| Android emulator (Pixel, API 24) | Android 7.0 | | Pending | Pending | |
| iOS simulator (iPhone, iOS 15) | iOS 15.0 | | Pending | Pending | Needs a Mac |
| Physical phone (R5CX31G8G1F) | | | | | |
