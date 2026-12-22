import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/auth/customer_session.dart';
import 'package:pbs_pawsitivecode/features/auth/customer_auth_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_profile_screen.dart';

void main() {
  testWidgets('customer profile follows the active session', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final session = CustomerSession.instance;
    session.isAuthenticated = false;
    session.updateFromAuth(
      email: 'mira.tan@example.com',
      name: 'Mira Tan',
      phone: '+60 12-3456789',
      isSignUp: true,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: CustomerProfileScreen(
          name: '',
          email: '',
          phone: '',
          signedIn: false,
        ),
      ),
    );

    expect(find.text('Sign in to view your profile'), findsOneWidget);
    expect(find.text('Dayang'), findsNothing);
    expect(find.text('Mira Tan'), findsNothing);

    session.isAuthenticated = true;
    await tester.pump();

    expect(find.text('Mira Tan'), findsOneWidget);
    final name = tester.widget<Text>(find.text('Mira Tan'));
    expect(name.style?.color, Colors.white);
    expect(find.text('mira.tan@example.com'), findsNWidgets(2));
    expect(find.text('+60 12-3456789'), findsOneWidget);

    session.updateFromAuth(
      email: 'mira.tan@example.com',
      name: '',
      phone: '',
      isSignUp: false,
    );
    await tester.pump();

    expect(find.text('Mira Tan'), findsOneWidget);
    expect(find.text('+60 12-3456789'), findsOneWidget);

    session.updateFromAuth(
      email: 'alex.river@example.com',
      name: '',
      phone: '',
      isSignUp: false,
    );
    await tester.pump();

    expect(find.text('Alex River'), findsOneWidget);
    expect(find.text('alex.river@example.com'), findsNWidgets(2));
    expect(find.text(CustomerSession.fallbackPhone), findsOneWidget);

    session.updateFromAuth(email: '', name: '', phone: '', isSignUp: true);
    session.isAuthenticated = false;
    await tester.pump();

    expect(find.text('Sign in to view your profile'), findsOneWidget);
    expect(find.text('Dayang'), findsNothing);
    expect(find.text('xxxx@gmail.com'), findsNothing);
    expect(find.text('+60 xx-xxxxxxx'), findsNothing);
  });

  testWidgets('personal details edit saves into the authenticated session', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final session = CustomerSession.instance;
    session.updateFromAuth(
      email: 'mira.tan@example.com',
      name: 'Mira Tan',
      phone: '+60 12-3456789',
      isSignUp: true,
    );
    session.isAuthenticated = true;

    await tester.pumpWidget(
      const MaterialApp(
        home: CustomerProfileScreen(
          name: '',
          email: '',
          phone: '',
          signedIn: true,
        ),
      ),
    );
    await tester.scrollUntilVisible(find.text('Personal details'), 300);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Personal details'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    expect(find.byType(EditProfileSheet), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(3));
    final nameInput = tester.widget<EditableText>(
      find.descendant(
        of: find.byType(TextFormField).first,
        matching: find.byType(EditableText),
      ),
    );
    expect(nameInput.style.color, Colors.black);
    await tester.enterText(find.byType(TextFormField).at(0), 'Alex River');
    await tester.enterText(find.byType(TextFormField).at(1), '+60 98-7654321');
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'alex.river@example.com',
    );
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.byType(EditProfileSheet), findsNothing);
    expect(session.currentUser?.name, 'Alex River');
    expect(session.currentUser?.phone, '+60987654321');
    expect(session.currentUser?.email, 'alex.river@example.com');
  });

  testWidgets('customer auth marks the session authenticated on success', (
    tester,
  ) async {
    final session = CustomerSession.instance;
    session.isAuthenticated = false;
    var authenticatedInCallback = false;

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerAuthScreen(
          onSubmit: () => authenticatedInCallback = session.isAuthenticated,
        ),
      ),
    );
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'new.customer@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.text('Login'));
    await tester.pump(const Duration(milliseconds: 601));
    await tester.pumpAndSettle();

    expect(session.isAuthenticated, isTrue);
    expect(authenticatedInCallback, isTrue);
    expect(session.currentUser?.email, 'new.customer@example.com');
  });

  testWidgets('unauthenticated customers cannot view profile details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final session = CustomerSession.instance;
    session.updateFromAuth(
      email: 'private@example.com',
      name: 'Private Customer',
      phone: '+60 12-3456789',
      isSignUp: true,
    );
    session.isAuthenticated = false;

    await tester.pumpWidget(
      const MaterialApp(
        home: CustomerProfileScreen(
          name: 'Guest',
          email: 'guest@example.com',
          phone: '+60 11-1111111',
          signedIn: false,
        ),
      ),
    );
    expect(find.text('Sign in to view your profile'), findsOneWidget);
    expect(
      find.text(
        'Please sign in or sign up first to access your customer profile.',
      ),
      findsOneWidget,
    );
    expect(find.text('Guest'), findsNothing);
    expect(find.text('Private Customer'), findsNothing);
    expect(find.text('Personal details'), findsNothing);
    expect(find.text('private@example.com'), findsNothing);
  });
}
