import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../../core/router/app_router.dart';
import '../../core/state/studio_repository.dart';

// Use the callable HTTP protocol with the project's existing HTTP dependency.
// No customer identifier or password is sent to the function.
Future<String> _request(User user, {required bool confirm}) async {
  final token = await user.getIdToken(confirm);
  if (token == null || FirebaseAuth.instance.currentUser?.uid != user.uid) {
    throw StateError('Sign in again');
  }
  final project = Firebase.app().options.projectId;
  final response = await http
      .post(
        Uri.https(
          'us-central1-$project.cloudfunctions.net',
          '/deleteCustomerAccount',
        ),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'data': {'confirm': confirm},
        }),
      )
      .timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) {
    throw StateError('Could not confirm account status');
  }
  final outcome = jsonDecode(response.body)['result']['outcome'];
  if (outcome is Map) {
    return 'Booking ${outcome["ref"]}: ${outcome["reason"]}. Open your profile and review this booking or contact the studio to resolve it before trying again.';
  }
  if (!const ['eligible', 'deleted', 'pending'].contains(outcome)) {
    throw StateError('Unknown account status');
  }
  return outcome as String;
}

Future<void> openAccountDeletion(BuildContext context) async {
  final user = Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser;
  final email = user?.email;
  if (user == null ||
      email == null ||
      !authState.isCustomer ||
      user.uid != authState.uid) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Sign in with your customer account first.'),
      ),
    );
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final result = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AccountDeletionDialog(
      check: () => _request(user, confirm: false),
      verify: (password) async {
        await user.reauthenticateWithCredential(
          EmailAuthProvider.credential(email: email, password: password),
        );
      },
      delete: () => _request(user, confirm: true),
    ),
  );
  if (result != 'deleted' && result != 'pending') return;
  if (authState.uid != null && authState.uid != user.uid) return;
  var message = result == 'deleted'
      ? 'Your account has been deleted.'
      : 'Deletion accepted. The studio system will retry unfinished cleanup.';
  try {
    studioRepository.signOutAll();
    await authState.signOut();
    await studioRepository.flush();
  } catch (_) {
    message = 'Deletion accepted. Local sign-out or cleanup could not be confirmed. Restart the app and check your session.';
  }
  router.go('/');
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

enum _Step { warning, password, confirm, blocked }

class AccountDeletionDialog extends StatefulWidget {
  const AccountDeletionDialog({
    super.key,
    required this.check,
    required this.verify,
    required this.delete,
  });
  final Future<String> Function() check;
  final Future<void> Function(String) verify;
  final Future<String> Function() delete;

  @override
  State<AccountDeletionDialog> createState() => _AccountDeletionDialogState();
}

class _AccountDeletionDialogState extends State<AccountDeletionDialog> {
  final password = TextEditingController();
  _Step step = _Step.warning;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> proceed() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (step == _Step.password) {
        if (password.text.isEmpty) {
          error = 'Enter your current password.';
          return;
        }
        await widget.verify(password.text).timeout(const Duration(seconds: 30));
        if (!mounted) return;
        password.clear();
        step = _Step.confirm;
        return;
      }
      final result = await (step == _Step.confirm
          ? widget.delete()
          : widget.check());
      if (!mounted) return;
      if (result == 'eligible') {
        step = _Step.password;
      } else if (result == 'deleted' || result == 'pending') {
        Navigator.pop(context, result);
      } else {
        step = _Step.blocked;
        error = result;
      }
    } catch (_) {
      if (!mounted) return;
      error = switch (step) {
        _Step.password =>
          'Verification failed. Check your password and connection.',
        _Step.confirm => 'Deletion status unknown. Check your connection and try again. If you cannot sign in, contact the studio.',
        _ => 'Could not check your bookings. Check your connection or sign in again.',
      };
      if (step == _Step.confirm) step = _Step.warning;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = step == _Step.blocked;
    final finalStep = step == _Step.confirm;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          blocked
              ? 'Resolve your booking first'
              : finalStep
              ? 'Permanently delete account?'
              : 'Delete account',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (step == _Step.warning)
              const Text(
                'You will lose access to your account, profile and saved items. The studio keeps booking and payment records, including receipts. Existing reviews may remain public. Deletion cannot be undone.',
              ),
            if (step == _Step.password)
              TextField(
                controller: password,
                autofocus: true,
                enabled: !busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
              ),
            if (finalStep)
              const Text(
                'This permanently removes your sign-in and profile. You cannot undo this action.',
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error!),
              ),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: LinearProgressIndicator(),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(blocked ? 'Back to profile' : 'Cancel'),
          ),
          if (!blocked)
            FilledButton(
              style: finalStep
                  ? FilledButton.styleFrom(
                      backgroundColor: Colors.red.shade800,
                      foregroundColor: Colors.white,
                    )
                  : null,
              onPressed: busy ? null : proceed,
              child: Text(
                finalStep
                    ? 'Delete permanently'
                    : step == _Step.password
                    ? 'Verify password'
                    : 'Check bookings',
              ),
            ),
        ],
      ),
    );
  }
}
