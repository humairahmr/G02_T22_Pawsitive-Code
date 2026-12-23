import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import 'models/my_booking.dart';

class BookingFeedback extends StatefulWidget {
  const BookingFeedback({
    super.key,
    required this.bookings,
    required this.bookingRef,
    required this.firestore,
  });

  final MyBookingStore bookings;
  final String bookingRef;
  final FirebaseFirestore firestore;

  @override
  State<BookingFeedback> createState() => _BookingFeedbackState();
}

class _BookingFeedbackState extends State<BookingFeedback> {
  late final review = widget.firestore
      .collection('reviews')
      .doc(widget.bookingRef);
  late final snapshots = review.snapshots();
  bool busy = false;
  bool submitted = false;

  bool get eligible {
    final mine = widget.bookings.byRef(widget.bookingRef);
    final admin = widget.bookings.paymentsOf(widget.bookingRef);
    return mine != null &&
        admin != null &&
        admin.isCompleted &&
        admin.isConfirmed &&
        !mine.when.isAfter(DateTime.now());
  }

  Future<void> _submit() async {
    if (busy || submitted || !eligible) return;
    setState(() => busy = true);
    try {
      final result = await showDialog<({int rating, String comment})>(
        context: context,
        builder: (_) => const _FeedbackDialog(),
      );
      if (result == null || !mounted || !eligible) return;
      await widget.firestore.runTransaction<void>((transaction) async {
        if ((await transaction.get(review)).exists) return;
        if (!mounted || !eligible) throw StateError('Booking unavailable');
        // Bookings retain the package name, so only link an unambiguous match.
        final name = widget.bookings.paymentsOf(widget.bookingRef)!.packageName;
        final matches = studioRepository.packages.packages.where(
          (p) => p.name == name,
        );
        transaction.set(review, {
          if (matches.length == 1) 'packageId': matches.single.id,
          'bookingRef': widget.bookingRef,
          'rating': result.rating,
          'review': result.comment,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });
      submitted = true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not submit feedback. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: snapshots,
    builder: (context, snapshot) {
      final done = submitted || snapshot.data?.exists == true;
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: done || busy ? null : _submit,
            child: Text(done ? 'Feedback submitted' : 'Leave feedback'),
          ),
        ),
      );
    },
  );
}

class _FeedbackDialog extends StatefulWidget {
  const _FeedbackDialog();

  @override
  State<_FeedbackDialog> createState() => _FeedbackDialogState();
}

class _FeedbackDialogState extends State<_FeedbackDialog> {
  int rating = 0;
  String comment = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Rate your session'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (int i = 1; i <= 5; i++)
              IconButton(
                tooltip: i == 1 ? '1 star' : '$i stars',
                icon: Icon(i <= rating ? Icons.star : Icons.star_border),
                color: i <= rating
                    ? DesignTokens.studioYellow
                    : DesignTokens.cardText,
                onPressed: () => setState(() => rating = i),
              ),
          ],
        ),
        TextField(
          decoration: const InputDecoration(labelText: 'Feedback (optional)'),
          minLines: 2,
          maxLines: 4,
          maxLength: 1000,
          onChanged: (value) => comment = value.trim(),
        ),
        const Text(
          'Your rating, feedback, package and booking reference will be publicly readable.',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: rating == 0
            ? null
            : () => Navigator.pop(context, (rating: rating, comment: comment)),
        child: const Text('Submit'),
      ),
    ],
  );
}
