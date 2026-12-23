import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;

import '../../core/domain/validators.dart';
import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/admin_booking.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

const _maxCommentLength = 500;
const _maxPhotos = 3;
const _maxStoredPhotoBytes = 900 * 1024;

const _reviewCategories = <(String key, String label)>[
  ('photography', 'Photography'),
  ('professionalism', 'Professionalism'),
  ('valueForMoney', 'Value for money'),
  ('photoEditing', 'Photo editing'),
];

class CustomerReviewScreen extends StatefulWidget {
  const CustomerReviewScreen({
    super.key,
    required this.bookingRef,
    this.store,
    this.firestore,
  });

  final String bookingRef;
  final MyBookingStore? store;
  final FirebaseFirestore? firestore;

  @override
  State<CustomerReviewScreen> createState() => _CustomerReviewScreenState();
}

class _CustomerReviewScreenState extends State<CustomerReviewScreen> {
  final _commentController = TextEditingController();
  final _ratings = <String, int>{
    for (final (key, _) in _reviewCategories) key: 0,
  };
  final _pickedPhotos = <Uint8List>[];

  bool _submitting = false;
  bool _pickingPhoto = false;
  Future<List<Uint8List>>? _savedPhotosFuture;
  int _loadedPhotoCount = -1;
  String? _loadedRef;

  MyBookingStore get _store =>
      widget.store ?? studioRepository.customerBookings;

  FirebaseFirestore? get _db =>
      widget.firestore ??
      (Firebase.apps.isEmpty ? null : FirebaseFirestore.instance);

  late var _reviewStream = _db
      ?.collection('reviews')
      .doc(widget.bookingRef)
      .snapshots();

  @override
  void didUpdateWidget(covariant CustomerReviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingRef != widget.bookingRef ||
        oldWidget.firestore != widget.firestore) {
      _reviewStream = _db
          ?.collection('reviews')
          .doc(widget.bookingRef)
          .snapshots();
      _savedPhotosFuture = null;
      _loadedPhotoCount = -1;
      _loadedRef = null;
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  bool _canWriteReview(MyBooking? mine, AdminBooking? admin) =>
      mine != null &&
      admin != null &&
      admin.isCompleted &&
      admin.isConfirmed &&
      !mine.when.isAfter(DateTime.now());

  bool get _allRated =>
      _ratings.values.every((value) => value >= 1 && value <= 5);

  double? get _averageRating {
    final values = _ratings.values.where((value) => value > 0).toList();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  Future<List<Uint8List>> _fetchSavedPhotos(int photoCount) async {
    final db = _db;
    if (db == null || photoCount <= 0) return const [];
    final snap = await db
        .collection('reviews')
        .doc(widget.bookingRef)
        .collection('photos')
        .get();
    final docs = snap.docs.toList()..sort((a, b) => a.id.compareTo(b.id));
    final result = <Uint8List>[];
    for (final doc in docs) {
      final raw = doc.data()['data'];
      if (raw is Blob) {
        result.add(raw.bytes);
      } else if (raw is Uint8List) {
        result.add(raw);
      } else if (raw is List) {
        result.add(Uint8List.fromList(raw.cast<int>()));
      }
    }
    return result;
  }

  Future<void> _pickPhoto() async {
    if (_pickingPhoto || _submitting || _pickedPhotos.length >= _maxPhotos) {
      return;
    }
    setState(() => _pickingPhoto = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png'],
      );
      if (!mounted || file == null) return;

      final size = await file.length();
      if (!mounted) return;
      if (size == null) {
        _showSnack('Could not read the selected photo.');
        return;
      }
      if (size > StudioValidators.maxReceiptBytes) {
        _showSnack('Photo must be 5 MB or smaller.');
        return;
      }

      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final compressed = _compressReviewPhoto(bytes);
      if (compressed == null) {
        _showSnack(
          'Could not process this image. Choose a smaller JPG or PNG.',
        );
        return;
      }
      setState(() => _pickedPhotos.add(compressed));
    } catch (_) {
      if (mounted) _showSnack('Could not select photo. Please try again.');
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  Uint8List? _compressReviewPhoto(Uint8List rawBytes) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) return null;
    var processed = decoded;
    const maxDim = 1200;
    if (decoded.width > maxDim || decoded.height > maxDim) {
      processed = decoded.width >= decoded.height
          ? img.copyResize(decoded, width: maxDim)
          : img.copyResize(decoded, height: maxDim);
    }
    var jpg = img.encodeJpg(processed, quality: 75);
    if (jpg.length > _maxStoredPhotoBytes) {
      jpg = img.encodeJpg(processed, quality: 55);
    }
    if (jpg.length > _maxStoredPhotoBytes) {
      processed = img.copyResize(processed, width: 800);
      jpg = img.encodeJpg(processed, quality: 50);
    }
    if (jpg.length > _maxStoredPhotoBytes) return null;
    return jpg;
  }

  Future<void> _submit(MyBooking mine, AdminBooking admin) async {
    if (_submitting || !_allRated || !_canWriteReview(mine, admin)) return;
    final db = _db;
    if (db == null) {
      _showSnack('Reviews are currently unavailable offline.');
      return;
    }
    setState(() => _submitting = true);
    try {
      final reviewRef = db.collection('reviews').doc(widget.bookingRef);
      final average = _averageRating!;
      final overallInt = average.round().clamp(1, 5);
      final comment = _commentController.text.trim();
      final matches = studioRepository.packages.packages.where(
        (p) => p.name == admin.packageName,
      );
      final photosSnapshot = List<Uint8List>.of(_pickedPhotos);

      await db.runTransaction<void>((transaction) async {
        if ((await transaction.get(reviewRef)).exists) return;
        transaction.set(reviewRef, {
          if (matches.length == 1) 'packageId': matches.single.id,
          'bookingRef': widget.bookingRef,
          'rating': overallInt,
          'averageRating': average,
          'ratings': Map<String, int>.of(_ratings),
          'photoCount': photosSnapshot.length,
          'review': comment,
          'createdAt': FieldValue.serverTimestamp(),
        });
        for (var i = 0; i < photosSnapshot.length; i++) {
          transaction.set(reviewRef.collection('photos').doc('$i'), {
            'data': Blob(photosSnapshot[i]),
            'contentType': 'image/jpeg',
          });
        }
      });

      if (!mounted) return;
      _showSnack('Review submitted. Thank you!');
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        context.go('/customer/profile');
      }
    } catch (_) {
      if (mounted) {
        _showSnack('Could not submit your review. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _previewPhoto(Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: DesignTokens.background,
        child: Stack(
          children: [
            InteractiveViewer(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store == null ? studioRepository : _store,
      builder: (context, _) {
        final mine = _store.byRef(widget.bookingRef);
        final admin = _store.paymentsOf(widget.bookingRef);
        if (mine == null || admin == null) {
          return const CustomerPage(
            title: 'Review',
            fallbackLocation: '/customer/profile',
            children: [
              WhiteCard(
                child: Text(
                  'Booking not found.',
                  style: TextStyle(color: DesignTokens.cardText),
                ),
              ),
            ],
          );
        }

        final stream = _reviewStream;
        if (stream == null) {
          return _buildBody(context, mine, admin, existingData: null);
        }
        return StreamBuilder(
          stream: stream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Scaffold(
                backgroundColor: DesignTokens.background,
                body: Center(child: CircularProgressIndicator()),
              );
            }
            final existing = snapshot.data?.exists == true
                ? snapshot.data!.data()
                : null;
            return _buildBody(context, mine, admin, existingData: existing);
          },
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    MyBooking mine,
    AdminBooking admin, {
    required Map<String, dynamic>? existingData,
  }) {
    final isSubmitted = existingData != null;
    final canWrite = _canWriteReview(mine, admin);

    final subtitle = isSubmitted
        ? 'Thank you for sharing your experience.'
        : 'How was your experience?';

    final sessionLine = [
      '${weekdayShort(mine.when)}, ${dayLabel(mine.when)} ${mine.when.year}',
      if (mine.location.trim().isNotEmpty) mine.location.trim(),
    ].join(' · ');

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScreenHeader(
          title: isSubmitted ? 'Your review' : 'Review',
          fallbackLocation: '/customer/profile',
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            subtitle,
            style: const TextStyle(color: Colors.white60, fontSize: 13),
          ),
        ),
      ],
    );

    if (!isSubmitted && !canWrite) {
      return CustomerPage(
        header: header,
        fallbackLocation: '/customer/profile',
        children: const [
          WhiteCard(
            child: Text(
              'You can write a review once your session has passed, all payments are completed, and the studio marks your booking as completed.',
              style: TextStyle(color: DesignTokens.cardText, height: 1.4),
            ),
          ),
        ],
      );
    }

    final displayedRatings = <String, int>{};
    double? displayedAverage;
    String displayedComment = '';
    String? adminReply;
    int savedPhotoCount = 0;

    if (existingData != null) {
      final rawMap = existingData['ratings'];
      final fallback =
          (existingData['rating'] as num?)?.round().clamp(1, 5) ?? 0;
      for (final (key, _) in _reviewCategories) {
        final rawValue = rawMap is Map ? rawMap[key] : null;
        displayedRatings[key] = rawValue is num
            ? rawValue.round().clamp(1, 5)
            : fallback;
      }
      displayedAverage =
          (existingData['averageRating'] as num?)?.toDouble() ??
          (fallback > 0 ? fallback.toDouble() : null);
      displayedComment = (existingData['review'] as String?)?.trim() ?? '';
      final reply = (existingData['adminReply'] as String?)?.trim();
      adminReply = reply == null || reply.isEmpty ? null : reply;
      savedPhotoCount = (existingData['photoCount'] as num?)?.toInt() ?? 0;
      if (_loadedRef != widget.bookingRef ||
          _loadedPhotoCount != savedPhotoCount) {
        _loadedRef = widget.bookingRef;
        _loadedPhotoCount = savedPhotoCount;
        _savedPhotosFuture = savedPhotoCount > 0
            ? _fetchSavedPhotos(savedPhotoCount)
            : null;
      }
    } else {
      displayedRatings.addAll(_ratings);
      displayedAverage = _averageRating;
    }

    final savedPhotosFuture = _savedPhotosFuture;

    return CustomerPage(
      header: header,
      fallbackLocation: '/customer/profile',
      bottom: isSubmitted
          ? null
          : CustomerBottomBar(
              buttonLabel: 'Submit review',
              isLoading: _submitting,
              onPressed: _allRated && !_submitting && !_pickingPhoto
                  ? () => _submit(mine, admin)
                  : null,
            ),
      children: [
        WhiteCard(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                admin.packageName,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: DesignTokens.cardText,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                sessionLine,
                style: const TextStyle(color: mutedText, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        WhiteCard(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
          child: Column(
            children: [
              for (final (key, label) in _reviewCategories) ...[
                _CategoryRatingRow(
                  label: label,
                  value: displayedRatings[key] ?? 0,
                  readOnly: isSubmitted,
                  onChanged: (rating) => setState(() => _ratings[key] = rating),
                ),
                const SizedBox(height: 8),
              ],
              const Divider(height: 20, color: Color(0xFFE0E0E0)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Your rating',
                    style: TextStyle(color: mutedText, fontSize: 14),
                  ),
                  Text(
                    displayedAverage == null
                        ? '- / 5'
                        : '${displayedAverage.toStringAsFixed(1)} / 5',
                    style: const TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          isSubmitted ? 'Your comment' : 'Tell us more',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 10),
        WhiteCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: isSubmitted
              ? Text(
                  displayedComment.isEmpty
                      ? 'No written feedback provided.'
                      : displayedComment,
                  style: TextStyle(
                    color: displayedComment.isEmpty
                        ? mutedText
                        : DesignTokens.cardText,
                    fontSize: 15,
                    height: 1.4,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _commentController,
                      minLines: 4,
                      maxLines: 6,
                      maxLength: _maxCommentLength,
                      buildCounter: (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => const SizedBox.shrink(),
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontSize: 15,
                      ),
                      decoration: const InputDecoration.collapsed(
                        hintText: 'Share what you loved about the session...',
                        hintStyle: TextStyle(color: mutedText),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _commentController,
                      builder: (_, value, _) => Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${value.text.length} / $_maxCommentLength',
                          style: const TextStyle(
                            color: mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 20),
        if (!isSubmitted) ...[
          const Text(
            'Add photos (optional)',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < _maxPhotos; i++) ...[
                _PhotoSlot(
                  bytes: i < _pickedPhotos.length ? _pickedPhotos[i] : null,
                  isPrimaryEmpty: i == _pickedPhotos.length,
                  isLoading: _pickingPhoto && i == _pickedPhotos.length,
                  onAdd: _pickPhoto,
                  onRemove: i < _pickedPhotos.length
                      ? () => setState(() => _pickedPhotos.removeAt(i))
                      : null,
                  onPreview: i < _pickedPhotos.length
                      ? () => _previewPhoto(_pickedPhotos[i])
                      : null,
                ),
                if (i < _maxPhotos - 1) const SizedBox(width: 12),
              ],
            ],
          ),
        ] else if (savedPhotoCount > 0 && savedPhotosFuture != null) ...[
          const Text(
            'Photos',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<Uint8List>>(
            future: savedPhotosFuture,
            builder: (context, photoSnap) {
              if (photoSnap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final photos = photoSnap.data ?? const [];
              if (photos.isEmpty) {
                return const Text(
                  'Could not load attached photos.',
                  style: TextStyle(color: Colors.white60, fontSize: 13),
                );
              }
              return Row(
                children: [
                  for (var i = 0; i < photos.length; i++) ...[
                    _PhotoSlot(
                      bytes: photos[i],
                      isPrimaryEmpty: false,
                      onAdd: null,
                      onRemove: null,
                      onPreview: () => _previewPhoto(photos[i]),
                    ),
                    if (i < photos.length - 1) const SizedBox(width: 12),
                  ],
                ],
              );
            },
          ),
        ],
        if (adminReply != null) ...[
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF2BF),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Studio reply',
                  style: TextStyle(
                    color: DesignTokens.cardText,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  adminReply,
                  style: const TextStyle(
                    color: DesignTokens.cardText,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}

class _CategoryRatingRow extends StatelessWidget {
  const _CategoryRatingRow({
    required this.label,
    required this.value,
    required this.readOnly,
    required this.onChanged,
  });

  final String label;
  final int value;
  final bool readOnly;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: DesignTokens.cardText, fontSize: 14),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var star = 1; star <= 5; star++)
              Semantics(
                button: !readOnly,
                label: '$label $star ${star == 1 ? 'star' : 'stars'}',
                child: InkResponse(
                  radius: 18,
                  onTap: readOnly ? null : () => onChanged(star),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 4,
                    ),
                    child: Icon(
                      star <= value
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: 26,
                      color: star <= value
                          ? DesignTokens.studioYellow
                          : const Color(0xFFBDBDBD),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _PhotoSlot extends StatelessWidget {
  const _PhotoSlot({
    required this.bytes,
    required this.isPrimaryEmpty,
    required this.onAdd,
    required this.onRemove,
    required this.onPreview,
    this.isLoading = false,
  });

  final Uint8List? bytes;
  final bool isPrimaryEmpty;
  final VoidCallback? onAdd;
  final VoidCallback? onRemove;
  final VoidCallback? onPreview;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final photoBytes = bytes;
    if (photoBytes != null) {
      return Stack(
        children: [
          GestureDetector(
            onTap: onPreview,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.memory(
                photoBytes,
                width: 76,
                height: 76,
                fit: BoxFit.cover,
              ),
            ),
          ),
          if (onRemove != null)
            Positioned(
              top: 4,
              right: 4,
              child: GestureDetector(
                onTap: onRemove,
                child: const CircleAvatar(
                  radius: 11,
                  backgroundColor: Colors.black87,
                  child: Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
            ),
        ],
      );
    }

    return InkWell(
      onTap: isLoading ? null : onAdd,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          color: const Color(0xFF423F38),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Center(
          child: isLoading
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : isPrimaryEmpty
              ? const Icon(
                  Icons.add,
                  color: DesignTokens.studioYellow,
                  size: 32,
                )
              : const Icon(
                  Icons.photo_camera_outlined,
                  color: Colors.white30,
                  size: 24,
                ),
        ),
      ),
    );
  }
}
