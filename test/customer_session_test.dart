import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/auth/customer_session.dart';

void main() {
  late CustomerSession session;

  setUp(() {
    session = CustomerSession();
  });

  tearDown(() {
    session.dispose();
  });

  test('stores entered sign-up details', () {
    session.updateFromAuth(
      email: 'alex@example.com',
      name: 'Alex Kim',
      phone: '+60123456789',
      isSignUp: true,
    );

    expect(session.profile?.name, 'Alex Kim');
    expect(session.profile?.email, 'alex@example.com');
    expect(session.profile?.phone, '+60123456789');
    expect(session.profile?.isSignUp, isTrue);
  });

  test('preserves details when signing in with the same email', () {
    session.updateFromAuth(
      email: 'alex@example.com',
      name: 'Alex Kim',
      phone: '+60123456789',
      isSignUp: true,
    );

    session.updateFromAuth(
      email: ' ALEX@example.com ',
      name: '',
      phone: '',
      isSignUp: false,
    );

    expect(session.profile?.name, 'Alex Kim');
    expect(session.profile?.email, 'ALEX@example.com');
    expect(session.profile?.phone, '+60123456789');
    expect(session.profile?.isSignUp, isFalse);
  });

  test('derives a display name and fallback phone for a new sign-in', () {
    session.updateFromAuth(
      email: 'jane.doe+studio@example.com',
      name: '',
      phone: '',
      isSignUp: false,
    );

    expect(session.profile?.name, 'Jane Doe Studio');
    expect(session.profile?.email, 'jane.doe+studio@example.com');
    expect(session.profile?.phone, CustomerSession.fallbackPhone);
  });
}
