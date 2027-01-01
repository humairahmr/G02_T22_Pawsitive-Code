import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

typedef Details = Map<String, dynamic>;
const _labels = {
  'location': 'Venue, address and town',
  'phone': 'Booking contact number',
  'note': 'Special requests and instructions',
};

DateTime? sessionInstant(String? raw) {
  if (raw == null || !raw.contains('T')) {
    return null;
  }
  return DateTime.tryParse(
    RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(raw) ? raw : '$raw+08:00',
  )?.toUtc();
}

class BookingAmendment extends StatelessWidget {
  const BookingAmendment(this.ref, {super.key, this.admin = false});
  final String ref;
  final bool admin;
  @override
  Widget build(BuildContext context) {
    if (Firebase.apps.isEmpty || FirebaseAuth.instance.currentUser == null) {
      return const SizedBox.shrink();
    }
    return StreamBuilder<DocumentSnapshot<Details>>(
      stream: FirebaseFirestore.instance
          .collection('bookings')
          .doc(ref)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text(
            'Booking changes unavailable. Please reconnect or contact the studio.',
          );
        }
        final data = snapshot.data?.data();
        if (data == null) {
          return const SizedBox.shrink();
        }
        return AmendmentPanel(
          key: ValueKey(ref),
          data: data,
          admin: admin,
          send: (input) async {
            final token = await FirebaseAuth.instance.currentUser?.getIdToken();
            if (token == null) {
              throw StateError('Sign in again');
            }
            final project = Firebase.app().options.projectId;
            final response = await http
                .post(
                  Uri.https(
                    'us-central1-$project.cloudfunctions.net',
                    '/amendBooking',
                  ),
                  headers: {
                    'Authorization': 'Bearer $token',
                    'Content-Type': 'application/json',
                  },
                  body: jsonEncode({
                    'data': {'ref': ref, ...input},
                  }),
                )
                .timeout(const Duration(seconds: 30));
            final body = jsonDecode(response.body);
            if (body['result']?['ok'] != true) {
              throw FormatException(
                body['error']?['message'] ?? 'Unable to save changes.',
              );
            }
          },
        );
      },
    );
  }
}

class AmendmentPanel extends StatefulWidget {
  const AmendmentPanel({
    super.key,
    required this.data,
    required this.admin,
    required this.send,
  });
  final Details data;
  final bool admin;
  final Future<void> Function(Details) send;
  @override
  State<AmendmentPanel> createState() => _PanelState();
}

class _PanelState extends State<AmendmentPanel> {
  bool busy = false;
  Future<void> act(String action) async {
    if (busy) {
      return;
    }
    final b = widget.data;
    final input = <String, dynamic>{
      'action': action,
      'id': b['amendment']?['id'],
    };
    final original = <String, String>{
      'location': b['session']?['location'] ?? '',
      'phone': b['customerPhone'] ?? '',
      'note': b['session']?['note'] ?? '',
    };
    final submit = action == 'submit';
    final needsReason = submit || action == 'reject';
    final changes = <String, String>{};
    final key = GlobalKey<FormState>();
    final label = const {
      'submit': 'Submit request',
      'reject': 'Reject',
      'approve': 'Approve',
      'withdraw': 'Withdraw',
    }[action]!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(submit ? 'Request changes' : '$label this request?'),
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (submit) ...[
                const Text(
                  'Your original booking remains valid until approval. Package, time, price and payment deadlines stay unchanged.',
                ),
                for (final field in _labels.keys)
                  TextFormField(
                    initialValue: original[field],
                    decoration: InputDecoration(labelText: _labels[field]),
                    maxLines: field == 'phone' ? 1 : 3,
                    maxLength: field == 'phone'
                        ? 25
                        : field == 'location'
                        ? 300
                        : 1000,
                    keyboardType: field == 'phone'
                        ? TextInputType.phone
                        : TextInputType.multiline,
                    onChanged: (value) {
                      if (value.trim() == original[field]) {
                        changes.remove(field);
                      } else {
                        changes[field] = value.trim();
                      }
                    },
                    validator: (value) =>
                        changes.containsKey(field) &&
                            field != 'note' &&
                            value!.trim().isEmpty
                        ? 'Required'
                        : null,
                  ),
              ],
              if (needsReason)
                TextFormField(
                  decoration: InputDecoration(
                    labelText: submit
                        ? 'Reason for change'
                        : 'Rejection reason',
                  ),
                  maxLength: 500,
                  maxLines: 2,
                  onChanged: (v) => input['reason'] = v.trim(),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Enter a reason'
                      : submit && changes.isEmpty
                      ? 'Change at least one field'
                      : null,
                ),
              if (!needsReason)
                Text(
                  action == 'approve'
                      ? 'Apply the requested details to this booking?'
                      : 'Your current booking will remain unchanged.',
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: Text(label),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) {
      return;
    }
    if (submit) {
      input['changes'] = changes;
    }
    setState(() => busy = true);
    var message = 'Booking change saved.';
    try {
      await widget.send(input);
    } on FormatException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Could not confirm the change. Check the booking status before retrying.';
    }
    if (!mounted) {
      return;
    }
    setState(() => busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.data;
    final a = b['amendment'];
    final pending = a?['status'] == 'pending';
    final start = sessionInstant(b['session']?['when'] ?? b['sessionAt']);
    final now = DateTime.now().toUtc();
    final active =
        start != null &&
        start.isAfter(now) &&
        b['isCompleted'] != true &&
        b['deposit']?['status'] != 'cancelled' &&
        b['balance']?['status'] != 'cancelled';
    final cutoff = start?.subtract(const Duration(days: 7));
    final local = cutoff
        ?.add(const Duration(hours: 8))
        .toString()
        .substring(0, 16);
    if (a == null && (widget.admin || !active)) {
      return const SizedBox.shrink();
    }
    Widget button(String action, String label) => OutlinedButton(
      onPressed: busy ? null : () => act(action),
      child: Text(label),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Booking changes',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (!widget.admin && active)
              Text('Request by $local (Malaysia time)'),
            if (a != null) ...[
              Text(
                'Status: ${a["status"]}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final field in _labels.keys)
                if (a['changes'].containsKey(field))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(
                      '${_labels[field]}\nOriginal: ${a["original"][field]}\nRequested: ${a["changes"][field] == "" ? "Remove" : a["changes"][field]}',
                    ),
                  ),
              Text('Reason: ${a["reason"]}'),
              if (a['status'] == 'rejected')
                Text('Rejection reason: ${a["decision"]}'),
              if (pending)
                const Text(
                  'The original booking remains valid until approval.',
                ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (pending && widget.admin)
              Wrap(
                spacing: 8,
                children: [
                  if (active) button('approve', 'Approve'),
                  button('reject', 'Reject'),
                ],
              ),
            if (pending && !widget.admin)
              button('withdraw', 'Withdraw request'),
            if (!pending && !widget.admin && active)
              if (!now.isAfter(cutoff!))
                button('submit', 'Request Changes')
              else
                const Text(
                  'Less than seven days remain. Contact the studio directly for changes.',
                ),
          ],
        ),
      ),
    );
  }
}
