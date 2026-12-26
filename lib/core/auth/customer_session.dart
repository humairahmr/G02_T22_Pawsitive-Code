import 'package:flutter/foundation.dart';

class CustomerProfileData {
  const CustomerProfileData({
    this.name,
    this.email,
    this.phone,
    this.isSignUp = false,
  });

  final String? name;
  final String? email;
  final String? phone;
  final bool isSignUp;
}

class CustomerSession extends ChangeNotifier {
  CustomerSession();

  static final CustomerSession instance = CustomerSession();

  static const String fallbackPhone = '+60 xx-xxxxxxx';

  CustomerProfileData? _currentUser;
  bool _isAuthenticated = false;
  String? _uid;
  String? _loginEmail;
  String? get uid => _uid;
  String? get loginEmail => _loginEmail;

  void authenticateUid(String uid) {
    if (_uid != uid) {
      _currentUser = null;
      _loginEmail = null;
    }
    _uid = uid;
    _isAuthenticated = true;
    notifyListeners();
  }

  CustomerProfileData? get currentUser => _currentUser;

  CustomerProfileData? get profile => _currentUser;

  bool get isAuthenticated => _isAuthenticated;

  set isAuthenticated(bool value) {
    if (_isAuthenticated == value) return;
    if (!value) {
      _uid = null;
      _loginEmail = null;
    }
    _isAuthenticated = value;
    notifyListeners();
  }

  void updateFromAuth({
    required String email,
    required String name,
    required String phone,
    required bool isSignUp,
  }) {
    final normalizedEmail = email.trim();
    _loginEmail = _nonEmpty(normalizedEmail)?.toLowerCase();
    final previous = _currentUser;

    if (isSignUp) {
      _currentUser = CustomerProfileData(
        name: _nonEmpty(name),
        email: _nonEmpty(normalizedEmail),
        phone: _nonEmpty(phone),
        isSignUp: true,
      );
    } else {
      final hasMatchingEmail =
          previous?.email?.trim().toLowerCase() ==
          normalizedEmail.toLowerCase();
      final previousName = hasMatchingEmail ? _nonEmpty(previous?.name) : null;
      final previousPhone = hasMatchingEmail
          ? _nonEmpty(previous?.phone)
          : null;

      _currentUser = CustomerProfileData(
        name: previousName ?? _displayNameFromEmail(normalizedEmail),
        email: _nonEmpty(normalizedEmail),
        phone: previousPhone ?? fallbackPhone,
        isSignUp: false,
      );
    }

    notifyListeners();
  }

  void updateProfile({
    required String name,
    required String email,
    required String phone,
  }) {
    _currentUser = CustomerProfileData(
      name: _nonEmpty(name),
      email: _nonEmpty(email),
      phone: _nonEmpty(phone),
      isSignUp: _currentUser?.isSignUp ?? false,
    );
    notifyListeners();
  }

  void restoreProfile(CustomerProfileData? profile) {
    _currentUser = profile;
    notifyListeners();
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String _displayNameFromEmail(String email) {
    final prefix = email.split('@').first;
    final words = prefix
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty);
    final name = words
        .map(
          (word) =>
              '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}',
        )
        .join(' ');
    return name.isEmpty ? 'Customer' : name;
  }
}
