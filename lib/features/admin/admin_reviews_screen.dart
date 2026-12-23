import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import 'models/admin_review.dart';
import 'models/studio_package.dart';

export 'models/admin_review.dart';

const _maxReplyLength = 500;

class AdminReviewsScreen extends StatefulWidget {
  const AdminReviewsScreen({
    super.key,
    this.reviews,
    this.firestore,
    this.onBack,
    this.onReplySelected,
    this.onReplySent,
    this.onPublicProfileChanged,
  });

  /// Fixed reviews to show (used in tests). When null, reviews are loaded
  /// from Firestore and replies and visibility changes are saved there.
  final List<AdminReview>? reviews;
  final FirebaseFirestore? firestore;
  final VoidCallback? onBack;

  /// Called when the admin taps Reply / Edit Reply.
  final ValueChanged<AdminReview>? onReplySelected;

  /// Called when the admin taps "Send reply".
  final void Function(AdminReview review, String reply)? onReplySent;

  final void Function(AdminReview review, bool isPublic)?
  onPublicProfileChanged;

  @override
  State<AdminReviewsScreen> createState() => _AdminReviewsScreenState();
}

class _AdminReviewsScreenState extends State<AdminReviewsScreen> {
  PackageCategory? _selectedCategory;
  final _publicVisibility = <String, bool>{};
  final _replies = <String, String>{};
  final _replyController = TextEditingController();
  String? _editingId;

  static final _filters = <(PackageCategory?, String)>[
    (null, 'ALL'),
    for (final c in PackageCategory.values) (c, c.label),
  ];

  /// Most reviews loaded at once. Enough for years of a small studio.
  static const _limit = 500;

  late final FirebaseFirestore? _db = widget.reviews != null
      ? null
      : widget.firestore ??
            (Firebase.apps.isEmpty ? null : FirebaseFirestore.instance);
  late final Stream<QuerySnapshot<Map<String, dynamic>>>? _stream = _db
      ?.collection('reviews')
      .orderBy('createdAt', descending: true)
      .limit(_limit)
      .snapshots();
  List<AdminReview> _shown = const [];

  @override
  void dispose() {
    _replyController.dispose();
    super.dispose();
  }

  void _startEditing(AdminReview review) {
    setState(() {
      _editingId = review.id;
      _replyController.text = _replies[review.id] ?? review.adminReply ?? '';
      _replyController.selection = TextSelection.collapsed(
        offset: _replyController.text.length,
      );
    });
    widget.onReplySelected?.call(review);
  }

  void _cancelEditing() {
    FocusScope.of(context).unfocus();
    setState(() => _editingId = null);
  }

  void _sendReply() {
    final id = _editingId;
    final text = _replyController.text.trim();
    if (id == null) return;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Write a reply before sending.')),
      );
      return;
    }
    final review = _shown.firstWhere((r) => r.id == id);
    final before = _replies[id];
    FocusScope.of(context).unfocus();
    setState(() {
      _replies[id] = text;
      _editingId = null;
    });
    widget.onReplySent?.call(review, text);
    _save(
      id,
      {'adminReply': text, 'repliedAt': FieldValue.serverTimestamp()},
      undo: () => before == null ? _replies.remove(id) : _replies[id] = before,
      error: 'Could not save the reply. Please try again.',
    );
  }

  void _setPublic(AdminReview review, bool value) {
    final before = _publicVisibility[review.id];
    setState(() => _publicVisibility[review.id] = value);
    widget.onPublicProfileChanged?.call(review, value);
    _save(
      review.id,
      {'isPublic': value},
      undo: () => before == null
          ? _publicVisibility.remove(review.id)
          : _publicVisibility[review.id] = before,
      error: 'Could not change the visibility. Please try again.',
    );
  }

  Future<void> _save(
    String id,
    Map<String, Object> data, {
    required VoidCallback undo,
    required String error,
  }) async {
    final db = _db;
    if (db == null) return;
    try {
      await db.collection('reviews').doc(id).update(data);
    } catch (_) {
      if (!mounted) return;
      setState(undo);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final fixed = widget.reviews;
    if (fixed != null) return _page(fixed);
    final stream = _stream;
    if (stream == null) return _page(const []);
    return StreamBuilder(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _page(const [], message: 'Could not load reviews.');
        }
        final docs = snapshot.data?.docs;
        if (docs == null) return _page(const [], loading: true);
        final rawById = <String, Map<String, dynamic>>{
          for (final doc in docs) doc.id: doc.data(),
        };
        // Names and packages appear once the booking and package lists load.
        return ListenableBuilder(
          listenable: studioRepository,
          builder: (context, _) => _page([
            for (final doc in docs)
              ?AdminReview.fromFirestore(
                doc.id,
                doc.data(),
                packageById: studioRepository.packages.byId,
                bookingByRef: studioRepository.bookings.byRef,
              ),
          ], rawById: rawById),
        );
      },
    );
  }

  Widget _page(
    List<AdminReview> reviews, {
    bool loading = false,
    String? message,
    Map<String, Map<String, dynamic>> rawById = const {},
  }) {
    _shown = reviews;
    final visibleReviews = _selectedCategory == null
        ? reviews
        : reviews
              .where((review) => review.category == _selectedCategory)
              .toList();
    final emptyText =
        message ??
        (reviews.isEmpty
            ? 'No reviews yet.'
            : 'No reviews in this category yet.');

    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  ScreenHeader(
                    title: 'Reviews',
                    fallbackLocation: '/admin/dashboard',
                    onBack: widget.onBack,
                  ),
                  const SizedBox(height: 28),
                  _RatingSummaryCard(summary: ReviewSummary.from(reviews)),
                  const SizedBox(height: 28),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final (category, label) in _filters) ...[
                          _ReviewFilterChip(
                            label: label,
                            selected: _selectedCategory == category,
                            onSelected: () {
                              setState(() {
                                _selectedCategory = category;
                              });
                            },
                          ),
                          if (category != PackageCategory.values.last)
                            const SizedBox(width: 10),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (loading)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (visibleReviews.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          emptyText,
                          style: const TextStyle(color: DesignTokens.cardText),
                        ),
                      ),
                    )
                  else
                    for (final review in visibleReviews) ...[
                      _ReviewCard(
                        review: review,
                        rawData: rawById[review.id],
                        firestore: _db,
                        reply: _replies[review.id] ?? review.adminReply,
                        isEditing: _editingId == review.id,
                        replyController: _replyController,
                        isPublic:
                            _publicVisibility[review.id] ?? review.isPublic,
                        onReplyPressed: () => _startEditing(review),
                        onPublicProfileChanged: (value) =>
                            _setPublic(review, value),
                      ),
                      const SizedBox(height: 20),
                    ],
                ],
              ),
            ),
            if (_editingId != null)
              _ReplyActionBar(onCancel: _cancelEditing, onSend: _sendReply),
          ],
        ),
      ),
    );
  }
}

class _ReplyActionBar extends StatelessWidget {
  const _ReplyActionBar({required this.onCancel, required this.onSend});

  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 56,
              child: FilledButton(
                onPressed: onCancel,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFC0392B),
                  foregroundColor: Colors.white,
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: SizedBox(
              height: 56,
              child: FilledButton(
                onPressed: onSend,
                style: FilledButton.styleFrom(
                  backgroundColor: DesignTokens.studioYellow,
                  foregroundColor: DesignTokens.cardText,
                ),
                child: const Text(
                  'Send reply',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingSummaryCard extends StatelessWidget {
  const _RatingSummaryCard({required this.summary});

  final ReviewSummary summary;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scoreBreakdown = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final category in PackageCategory.values)
                  _CategoryScoreRow(
                    category: category.label,
                    score: summary.byCategory[category],
                  ),
              ],
            );
            final overallScore = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  summary.average?.toStringAsFixed(1) ?? '-',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: DesignTokens.cardText,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.star,
                  color: DesignTokens.studioYellow,
                  size: 32,
                ),
              ],
            );
            final reviewCount = DecoratedBox(
              decoration: const ShapeDecoration(
                color: DesignTokens.cardText,
                shape: StadiumBorder(),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Text(
                  summary.count == 1 ? '1 review' : '${summary.count} reviews',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            );

            if (constraints.maxWidth < 380) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  overallScore,
                  reviewCount,
                  const SizedBox(height: 16),
                  scoreBreakdown,
                ],
              );
            }

            return Row(
              children: [
                SizedBox(
                  width: 142,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [overallScore, reviewCount],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: scoreBreakdown),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CategoryScoreRow extends StatelessWidget {
  const _CategoryScoreRow({required this.category, required this.score});

  final String category;

  /// Null when the category has no reviews yet.
  final double? score;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 26,
      child: Row(
        children: [
          SizedBox(
            width: 82,
            child: Text(
              category,
              style: const TextStyle(color: Color(0xFF757575), fontSize: 12),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: (score ?? 0) / 5,
                minHeight: 5,
                backgroundColor: const Color(0xFFE8E8E8),
                color: DesignTokens.studioYellow,
              ),
            ),
          ),
          SizedBox(
            width: 34,
            child: Text(
              score?.toStringAsFixed(1) ?? '-',
              textAlign: TextAlign.end,
              style: const TextStyle(color: Color(0xFF757575), fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewFilterChip extends StatelessWidget {
  const _ReviewFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? DesignTokens.studioYellow : const Color(0xFF48453F),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onSelected,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? DesignTokens.cardText : Colors.white,
                fontSize: 12,
                letterSpacing: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.review,
    required this.reply,
    required this.isEditing,
    required this.replyController,
    required this.isPublic,
    required this.onReplyPressed,
    required this.onPublicProfileChanged,
    this.rawData,
    this.firestore,
  });

  final AdminReview review;
  final String? reply;
  final bool isEditing;
  final TextEditingController replyController;
  final bool isPublic;
  final VoidCallback onReplyPressed;
  final ValueChanged<bool> onPublicProfileChanged;
  final Map<String, dynamic>? rawData;
  final FirebaseFirestore? firestore;

  static const _categoryLabels = <(String, String)>[
    ('photography', 'Photography'),
    ('professionalism', 'Professionalism'),
    ('valueForMoney', 'Value for money'),
    ('photoEditing', 'Photo editing'),
  ];

  @override
  Widget build(BuildContext context) {
    final hasReply = reply?.trim().isNotEmpty ?? false;
    final averageRating = (rawData?['averageRating'] as num?)?.toDouble();
    final rawRatings = rawData?['ratings'];
    final photoCount = (rawData?['photoCount'] as num?)?.toInt() ?? 0;

    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    review.customerName,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: DesignTokens.cardText,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _StarRating(
                  rating: review.rating,
                  averageRating: averageRating,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              review.dateLabel.isEmpty
                  ? review.session
                  : '${review.session} - ${review.dateLabel}',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: const Color(0xFF858585), fontSize: 14),
            ),
            if (rawRatings is Map) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final (key, label) in _categoryLabels)
                    if (rawRatings[key] is num)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F3F3),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$label: ${(rawRatings[key] as num).toInt()}/5',
                          style: const TextStyle(
                            color: DesignTokens.cardText,
                            fontSize: 12,
                          ),
                        ),
                      ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Text(
              review.review.isEmpty
                  ? 'No written feedback.'
                  : '"${review.review}"',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: review.review.isEmpty
                    ? const Color(0xFF858585)
                    : DesignTokens.cardText,
                height: 1.4,
              ),
            ),
            if (photoCount > 0 && firestore != null) ...[
              const SizedBox(height: 12),
              _AdminReviewPhotos(firestore: firestore!, reviewId: review.id),
            ],
            if (isEditing) ...[
              const SizedBox(height: 12),
              const Divider(height: 1, color: DesignTokens.studioYellow),
              const SizedBox(height: 12),
              _ReplyEditor(controller: replyController),
            ] else if (hasReply) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF2BF),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  'Your reply: $reply',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: DesignTokens.cardText,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (!isEditing)
              const Divider(height: 1, color: DesignTokens.studioYellow),
            LayoutBuilder(
              builder: (context, constraints) {
                final replyButton = TextButton.icon(
                  onPressed: onReplyPressed,
                  style: TextButton.styleFrom(
                    foregroundColor: DesignTokens.cardText,
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: Icon(
                    hasReply ? Icons.edit_outlined : Icons.reply,
                    size: 18,
                  ),
                  label: Text(hasReply ? 'Edit Reply' : 'Reply'),
                );
                final profileSwitch = MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Switch.adaptive(
                    value: isPublic,
                    onChanged: onPublicProfileChanged,
                    activeTrackColor: DesignTokens.studioYellow,
                    activeThumbColor: Colors.white,
                    inactiveTrackColor: const Color(0xFFB0B0B0),
                    inactiveThumbColor: const Color(0xFF555555),
                  ),
                );
                final profileLabel = Text(
                  'Show on public profile',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: const Color(0xFF858585)),
                );

                if (constraints.maxWidth < 440) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: replyButton,
                      ),
                      Row(
                        children: [
                          Expanded(child: profileLabel),
                          profileSwitch,
                        ],
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    replyButton,
                    const Spacer(),
                    profileLabel,
                    const SizedBox(width: 4),
                    profileSwitch,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ReplyEditor extends StatelessWidget {
  const _ReplyEditor({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F1F1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            minLines: 3,
            maxLines: 5,
            inputFormatters: [
              LengthLimitingTextInputFormatter(_maxReplyLength),
            ],
            style: const TextStyle(color: DesignTokens.cardText, fontSize: 16),
            decoration: const InputDecoration.collapsed(
              hintText: 'Write your reply',
              hintStyle: TextStyle(color: Color(0xFF858585)),
            ),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${value.text.length} / $_maxReplyLength',
                style: const TextStyle(color: Color(0xFF858585), fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StarRating extends StatelessWidget {
  const _StarRating({required this.rating, this.averageRating});

  final int rating;
  final double? averageRating;

  @override
  Widget build(BuildContext context) {
    final score = averageRating ?? rating.toDouble();
    return Semantics(
      label: 'Rated ${score.toStringAsFixed(1)} out of 5 stars',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 1; index <= 5; index++)
                Icon(
                  Icons.star,
                  size: 20,
                  color: index <= rating
                      ? DesignTokens.studioYellow
                      : const Color(0xFFBDBDBD),
                ),
            ],
          ),
          Text(
            'Rated ${score.toStringAsFixed(1)}/5.0 by users',
            style: const TextStyle(
              color: Color(0xFF757575),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminReviewPhotos extends StatefulWidget {
  const _AdminReviewPhotos({required this.firestore, required this.reviewId});

  final FirebaseFirestore firestore;
  final String reviewId;

  @override
  State<_AdminReviewPhotos> createState() => _AdminReviewPhotosState();
}

class _AdminReviewPhotosState extends State<_AdminReviewPhotos> {
  late Future<List<Uint8List>> _photosFuture = _load();

  @override
  void didUpdateWidget(covariant _AdminReviewPhotos oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reviewId != widget.reviewId ||
        oldWidget.firestore != widget.firestore) {
      _photosFuture = _load();
    }
  }

  Future<List<Uint8List>> _load() async {
    final snap = await widget.firestore
        .collection('reviews')
        .doc(widget.reviewId)
        .collection('photos')
        .get();
    final docs = snap.docs.toList()..sort((a, b) => a.id.compareTo(b.id));
    final photos = <Uint8List>[];
    for (final doc in docs) {
      final raw = doc.data()['data'];
      if (raw is Blob) {
        photos.add(raw.bytes);
      } else if (raw is Uint8List) {
        photos.add(raw);
      } else if (raw is List) {
        photos.add(Uint8List.fromList(raw.cast<int>()));
      }
    }
    return photos;
  }

  void _openPreview(Uint8List bytes) {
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
    return FutureBuilder<List<Uint8List>>(
      future: _photosFuture,
      builder: (context, snapshot) {
        final photos = snapshot.data ?? const [];
        if (photos.isEmpty) return const SizedBox.shrink();
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final bytes in photos)
              GestureDetector(
                onTap: () => _openPreview(bytes),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(
                    bytes,
                    width: 72,
                    height: 72,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
