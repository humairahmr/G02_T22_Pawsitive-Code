# LOGTEST - Admin frontend
20 December 2026 - Flutter widget tests on Windows - Base dcd61a8

In VS Code choose **Studio UI (demo)** and press F5. Choose **Admin > Use demo admin > Login**. The debug preview uses in-memory sample data. Restart the app to reset it. Use **Studio (normal startup)** for the existing application.

| Test | Observation | Result |
| --- | --- | --- |
| D01 | At 1280 x 720 the Admin card opens the login form and fields stay within 480 logical pixels. | Pass |
| D02 | Resize to 360 x 520. Scroll to the demo button and populate admin@example.com. The keyboard closes on autofill. | Pass |
| D03 | Enter wrongpass and tap Login. The form shows a credential error. | Pass |
| D04 | Refill with the demo button and tap Login. The admin dashboard opens. | Pass |
| R01 | Normal login retains its full-width layout and signed-out admin routes redirect to login. | Pass |
| R02 | Customer profile expects Wedding Classic in upcoming shoots. The widget is absent on both the original and modified versions. | Existing failure |

## Verification

- Full suite with `flutter test --no-pub` - 57 passed, 1 failed (R02).
- Previous baseline run on unchanged main with `flutter test --no-pub test/widget_test.dart` - 35 passed, 1 failed (R02).
- Dart analysis of the four changed Dart files found no issues.
- D01-D04 run together in `test/admin_demo_test.dart`. The test invokes the demo entry point. VS Code F5 and native device interaction were not manually verified.
- No backend code or Firebase accounts changed. The demo password is `password123` and is only for the local preview.
