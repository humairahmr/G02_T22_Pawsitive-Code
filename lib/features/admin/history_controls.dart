import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';

class HistoryControls extends StatefulWidget {
  const HistoryControls({super.key, this.uid, this.search = ''});
  final String? uid;
  final String search;
  @override
  State<HistoryControls> createState() => _HistoryControlsState();
}

class _HistoryControlsState extends State<HistoryControls> {
  bool busy = false;
  bool more = true;
  String? message;

  @override
  void initState() {
    super.initState();
    if (widget.uid != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) load();
      });
    }
  }

  Future<void> load({String? ref}) async {
    final fetch = studioRepository.loadHistory;
    if (busy || fetch == null) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final result = await fetch(uid: widget.uid, ref: ref);
      if (!mounted) return;
      if (ref == null) {
        more = result;
      } else if (widget.search.trim().toUpperCase() == ref) {
        message = result
            ? 'Booking loaded. Check the active filters if it is hidden.'
            : 'No booking found for $ref.';
      }
    } catch (_) {
      message = 'Could not load booking history. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void didUpdateWidget(HistoryControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.search != widget.search) message = null;
  }

  @override
  Widget build(BuildContext context) {
    if (studioRepository.loadHistory == null) return const SizedBox.shrink();
    final ref = widget.search.trim().toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (busy)
          const LinearProgressIndicator()
        else if (ref.isNotEmpty)
          TextButton.icon(
            onPressed: () => load(ref: ref),
            icon: const Icon(Icons.search),
            label: const Text('Find exact booking reference in all history'),
          )
        else if (more)
          TextButton.icon(
            onPressed: () => load(),
            icon: const Icon(Icons.history),
            label: const Text('Load older bookings'),
          )
        else
          const Text('All available bookings loaded'),
        if (message != null) Text(message!),
      ],
    );
  }
}
