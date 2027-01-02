import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'customer_session.dart';

enum AuthRole { none, customer, admin }

const _offlineMessage =
    'Cannot reach the server. Check your connection and try again.';

class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

class AuthState extends ChangeNotifier {
  AuthState({bool bindFirebase = true}) {
    if (bindFirebase && Firebase.apps.isNotEmpty) {
      _authSub = FirebaseAuth.instance.authStateChanges().listen(
        _onUserChanged,
      );
    }
  }

  StreamSubscription<User?>? _authSub;
  AuthRole _role = AuthRole.none;
  String? _uid;
  bool _emailVerified = false;
  String _displayName = '';

  bool get isSignedIn => _role != AuthRole.none;
  bool get isAdmin => _role == AuthRole.admin;
  bool get isCustomer => _role == AuthRole.customer;
  String? get uid => _uid;
  bool get emailVerified => _emailVerified;
  AuthRole get role => _role;

  /// The signed-in person's name (profile name, else the start of their
  /// email), e.g. for the admin dashboard greeting.
  String get displayName => _displayName;

  Future<void> _onUserChanged(User? user) async {
    if (user == null) {
      _role = AuthRole.none;
      _uid = null;
      _emailVerified = false;
      _displayName = '';
      CustomerSession.instance.isAuthenticated = false;
      notifyListeners();
      return;
    }

    if (_uid != user.uid) CustomerSession.instance.isAuthenticated = false;
    _uid = user.uid;
    _emailVerified = user.emailVerified;
    final resolvedRole = await _resolveRole(user);
    if (_uid != user.uid) return;
    _role = resolvedRole;
    if (resolvedRole == AuthRole.customer) {
      CustomerSession.instance.authenticateUid(user.uid);
      await _hydrateCustomerProfile(user);
    } else {
      CustomerSession.instance.isAuthenticated = false;
    }
    notifyListeners();
  }

  void _rememberName(User user, String? profileName) {
    final candidates = [
      profileName,
      user.displayName,
      user.email?.split('@').first,
    ];
    _displayName = candidates
        .map((n) => n?.trim() ?? '')
        .firstWhere((n) => n.isNotEmpty, orElse: () => '');
  }

  Future<AuthRole> _resolveRole(User user) async {
    _rememberName(user, null);
    try {
      final token = await user.getIdTokenResult();
      final claimRole = token.claims?['role'] as String?;
      if (claimRole == 'admin') return AuthRole.admin;

      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      _rememberName(user, snap.data()?['name'] as String?);
      final docRole = snap.data()?['role'] as String?;
      if (docRole == 'admin') return AuthRole.admin;
    } catch (_) {
      // Fall back to customer if claims/doc are unavailable offline.
    }
    return AuthRole.customer;
  }

  Future<void> _hydrateCustomerProfile(User user) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (_uid != user.uid) return;
      final data = snap.data();
      CustomerSession.instance.updateFromAuth(
        email: (data?['email'] as String?) ?? user.email ?? '',
        name: (data?['name'] as String?) ?? user.displayName ?? '',
        phone: (data?['phone'] as String?) ?? '',
        isSignUp: true,
      );
    } catch (_) {
      if (_uid == user.uid && user.email != null) {
        CustomerSession.instance.updateFromAuth(
          email: user.email!,
          name: user.displayName ?? '',
          phone: '',
          isSignUp: false,
        );
      }
    }
  }

  /// Signs in a customer via Firebase Auth (when initialized) or local test mode.
  Future<void> signInCustomer({
    required String email,
    required String password,
  }) async {
    if (Firebase.apps.isEmpty) {
      signInAs(AuthRole.customer);
      return;
    }
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = cred.user;
      if (user != null) {
        await _onUserChanged(user);
      }
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyAuthError(e));
    }
  }

  /// Registers a customer via Firebase Auth + records PDPA consent in `users/{uid}`.
  Future<void> signUpCustomer({
    required String name,
    required String phone,
    required String email,
    required String password,
    String privacyVersion = '1.0',
  }) async {
    if (Firebase.apps.isEmpty) {
      signInAs(AuthRole.customer);
      return;
    }
    try {
      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = cred.user;
      if (user != null) {
        await user.updateDisplayName(name);
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'name': name,
          'phone': phone,
          'email': email,
          'role': 'customer',
          'termsAcceptedAt': FieldValue.serverTimestamp(),
          'privacyVersion': privacyVersion,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        await user.sendEmailVerification();
        await _onUserChanged(user);
      }
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyAuthError(e));
    }
  }

  /// Signs in an admin and verifies `role == 'admin'` via claims or Firestore.
  Future<void> signInAdmin({
    required String email,
    required String password,
  }) async {
    if (Firebase.apps.isEmpty) {
      // Offline sign-in is only for tests and debug runs. A real build that
      // can't reach Firebase must never let anyone in as admin.
      if (kReleaseMode) throw const AuthFailure(_offlineMessage);
      signInAs(AuthRole.admin);
      return;
    }
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = cred.user;
      if (user == null) throw const AuthFailure('Sign in failed.');
      final role = await _resolveRole(user);
      if (role != AuthRole.admin) {
        await FirebaseAuth.instance.signOut();
        _role = AuthRole.none;
        _uid = null;
        notifyListeners();
        throw const AuthFailure('No admin access.');
      }
      _role = AuthRole.admin;
      if (_uid != user.uid) CustomerSession.instance.isAuthenticated = false;
      _uid = user.uid;
      _emailVerified = user.emailVerified;
      notifyListeners();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyAuthError(e));
    }
  }

  Future<void> sendPasswordReset(String email) async {
    if (Firebase.apps.isEmpty) return;
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyAuthError(e));
    }
  }

  void signInAs(AuthRole role, {String? uid}) {
    _role = role;
    if (role == AuthRole.none) {
      _uid = null;
    } else if (uid != null) {
      _uid = uid;
    } else if (Firebase.apps.isNotEmpty) {
      _uid = FirebaseAuth.instance.currentUser?.uid ?? _uid;
    } else {
      _uid = null;
    }
    if (role == AuthRole.customer && _uid != null) {
      CustomerSession.instance.authenticateUid(_uid!);
    } else {
      CustomerSession.instance.isAuthenticated = role == AuthRole.customer;
    }
    notifyListeners();
  }

  /// Runs before signing out while still signed in, e.g. to remove this
  /// device's notification token. Failures never block signing out.
  Future<void> Function()? beforeSignOut;

  Future<void> signOut() async {
    try {
      await beforeSignOut?.call();
    } catch (e) {
      debugPrint('Before sign-out step failed: $e');
    }
    _role = AuthRole.none;
    _uid = null;
    _emailVerified = false;
    CustomerSession.instance.isAuthenticated = false;
    CustomerSession.instance.restoreProfile(null);
    if (Firebase.apps.isNotEmpty) {
      await FirebaseAuth.instance.signOut();
    }
    notifyListeners();
  }

  static String _friendlyAuthError(FirebaseAuthException e) {
    return switch (e.code) {
      'user-not-found' ||
      'wrong-password' ||
      'invalid-credential' => 'Invalid email or password.',
      'email-already-in-use' => 'An account already exists with this email.',
      'weak-password' => 'Please choose a stronger password (8+ characters).',
      'too-many-requests' => 'Too many attempts. Please wait and try again.',
      'network-request-failed' => 'Network error. Check your connection.',
      _ => e.message ?? 'Authentication failed. Please try again.',
    };
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }
}
