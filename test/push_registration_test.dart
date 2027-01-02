import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/notifications/push_registration.dart';

class _FakeClient implements PushClient {
  bool allow = true;
  String? nextToken = 'token-1';
  final topics = <String>{};
  final refresh = StreamController<String>.broadcast();
  int permissionAsks = 0;
  int tokenDeletes = 0;
  int subscribeCalls = 0;

  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return allow;
  }

  @override
  Future<String?> getToken() async => nextToken;

  @override
  Stream<String> get onTokenRefresh => refresh.stream;

  @override
  Future<void> subscribeToTopic(String topic) async {
    subscribeCalls++;
    topics.add(topic);
  }

  @override
  Future<void> unsubscribeFromTopic(String topic) async => topics.remove(topic);

  @override
  Future<void> deleteToken() async {
    tokenDeletes++;
    topics.clear(); // A deleted token loses its topics too.
    nextToken = 'token-${tokenDeletes + 1}';
  }
}

/// Stands in for `users/{uid}.fcmToken` in Firestore.
class _FakeStore implements PushTokenStore {
  final tokens = <String, String>{};
  bool failWrites = false;

  @override
  Future<void> save(String uid, String token) async {
    if (failWrites) throw Exception('permission-denied');
    tokens[uid] = token;
  }

  @override
  Future<void> clear(String uid, String token) async {
    if (failWrites) throw Exception('permission-denied');
    if (tokens[uid] == token) tokens.remove(uid);
  }
}

void main() {
  late _FakeClient client;
  late _FakeStore store;
  late PushRegistration push;

  setUp(() {
    client = _FakeClient();
    store = _FakeStore();
    push = PushRegistration(client: client, store: store);
  });

  tearDown(() => push.dispose());

  test('an admin gets new booking alerts and their token is saved', () async {
    await push.register('admin-1', PushAudience.admin);

    expect(client.topics, {adminBookingsTopic});
    expect(store.tokens['admin-1'], 'token-1');
    expect(push.receivesAdminBookings, isTrue);
  });

  test(
    'a customer token is saved for payment results, no admin topic',
    () async {
      await push.register('cust-1', PushAudience.customer);

      expect(store.tokens['cust-1'], 'token-1');
      expect(client.topics, isEmpty);
      expect(push.receivesAdminBookings, isFalse);
    },
  );

  test(
    'notifications turned off: nothing is registered and nothing breaks',
    () async {
      client.allow = false;
      await push.register('cust-1', PushAudience.customer);

      expect(push.permissionDenied, isTrue);
      expect(store.tokens, isEmpty);
      expect(push.registeredUid, isNull);
    },
  );

  test('no token from the device: nothing is saved', () async {
    client.nextToken = null;
    await push.register('cust-1', PushAudience.customer);
    expect(store.tokens, isEmpty);
  });

  test('a refreshed token replaces the saved one', () async {
    await push.register('cust-1', PushAudience.customer);
    client.refresh.add('token-new');
    await pumpEventQueue();

    expect(store.tokens['cust-1'], 'token-new');
    expect(push.token, 'token-new');
  });

  test('signing in again does not register twice', () async {
    await push.register('admin-1', PushAudience.admin);
    await push.register('admin-1', PushAudience.admin);

    expect(client.permissionAsks, 1);
    expect(client.subscribeCalls, 1);
  });

  test(
    'sign-out removes the topic, the saved token and the device token',
    () async {
      await push.register('admin-1', PushAudience.admin);
      await push.unregister();

      expect(client.topics, isEmpty);
      expect(store.tokens, isEmpty);
      expect(client.tokenDeletes, 1);
      expect(push.registeredUid, isNull);
      // A second call after Firebase sign-out does nothing.
      await push.unregister();
      expect(client.tokenDeletes, 1);
    },
  );

  test('admin signs out, customer signs in on the same phone', () async {
    await push.register('admin-1', PushAudience.admin);
    await push.unregister();
    await push.register('cust-1', PushAudience.customer);

    expect(client.topics, isEmpty, reason: 'no admin booking alerts');
    expect(store.tokens.containsKey('admin-1'), isFalse);
    expect(store.tokens['cust-1'], 'token-2', reason: 'a fresh token');
  });

  test('switching accounts without signing out still cleans up', () async {
    await push.register('admin-1', PushAudience.admin);
    await push.register('cust-1', PushAudience.customer);

    expect(client.topics, isEmpty);
    expect(store.tokens.keys, ['cust-1']);
  });

  test(
    'a cleanup that cannot reach Firestore still deletes the device token',
    () async {
      await push.register('cust-1', PushAudience.customer);
      store.failWrites = true;
      await push.unregister();

      expect(client.tokenDeletes, 1);
      expect(push.registeredUid, isNull);
    },
  );

  test('a failed save is logged, not thrown', () async {
    store.failWrites = true;
    await expectLater(
      push.register('cust-1', PushAudience.customer),
      completes,
    );
  });

  test('tapping a notification opens the right booking screen', () {
    expect(bookingRouteFor('BBS-1', isAdmin: true), '/admin/bookings/BBS-1');
    expect(
      bookingRouteFor('BBS-1', isAdmin: false),
      '/customer/bookings/BBS-1',
    );
    expect(bookingRouteFor(null, isAdmin: true), isNull);
  });
}
