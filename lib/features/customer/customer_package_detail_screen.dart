import 'shoot.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/admin_review.dart' show formatReviewDate;
import '../admin/models/payment_review.dart' show formatRm;
import '../admin/models/studio_package.dart';
import 'customer_widgets.dart';

class CustomerPackageDetailScreen extends StatefulWidget {
  const CustomerPackageDetailScreen({
    super.key,
    required this.package,
    this.onBook,
    this.firestore,
  });

  final StudioPackage package;
  final FirebaseFirestore? firestore;
  final VoidCallback? onBook;

  @override
  State<CustomerPackageDetailScreen> createState() =>
      _CustomerPackageDetailScreenState();
}

class _CustomerPackageDetailScreenState
    extends State<CustomerPackageDetailScreen> {
  int selected = 0;

  Widget _photo(Uint8List bytes) => Image.memory(
    bytes,
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    errorBuilder: (_, _, _) => _fallback,
  );

  static const _fallback = Center(
    child: Icon(Icons.photo_camera_outlined, color: Colors.white38),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) {
        final p =
            studioRepository.packages.byId(widget.package.id) ?? widget.package;
        if (!p.visible) {
          return CustomerPage(
            title: 'Details',
            fallbackLocation: '/customer/explore',
            children: const [
              WhiteCard(
                child: Text(
                  'This package is no longer available.',
                  style: TextStyle(color: DesignTokens.cardText),
                ),
              ),
            ],
          );
        }
        final photos = p.photos;
        final current = selected < photos.length ? selected : 0;
        final isSaved = studioRepository.isPackageSaved(p.id);
        final activeOffer = studioRepository.activeOfferForPackage(p.id);
        final displayPrice = activeOffer?.applyToPrice(p.price) ?? p.price;
        return CustomerPage(
          fallbackLocation: '/customer/explore',
          header: Row(
            children: [
              const AppBackButton(fallbackLocation: '/customer/explore'),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Details',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              IconButton.filledTonal(
                tooltip: isSaved ? 'Remove from saved' : 'Save package',
                onPressed: () {
                  studioRepository.toggleSavedPackage(p.id);
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          isSaved
                              ? 'Removed from Saved.'
                              : 'Saved ${p.customerTitle}!',
                        ),
                      ),
                    );
                },
                icon: Icon(isSaved ? Icons.favorite : Icons.favorite_border),
              ),
              IconButton.filledTonal(
                tooltip: 'Share',
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text:
                          '${p.customerTitle} (${formatRm(displayPrice)}) – Blackbox Studio',
                    ),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Package details copied to share.'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.share_outlined),
              ),
            ],
          ),
          bottom: CustomerBottomBar(
            label: activeOffer != null ? 'Promo total (paid in full)' : 'Total',
            value: formatRm(displayPrice),
            buttonLabel: 'Book this package',
            onPressed: widget.onBook,
          ),
          children: [
            Container(
              height: 280,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF4A4640),
                borderRadius: BorderRadius.circular(28),
              ),
              child: photos.isEmpty
                  ? Shoot.forPackage(p).photo.image(Shoot.forPackage(p).icon)
                  : _photo(photos[current]),
            ),
            if (photos.length > 1) ...[
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.maxWidth / 4;
                  return SizedBox(
                    height: size,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemExtent: size,
                      itemCount: photos.length,
                      itemBuilder: (context, i) => GestureDetector(
                        onTap: () => setState(() => selected = i),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: const Color(0xFF4A4640),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _photo(photos[i]),
                              if (i == 3 && photos.length > 4)
                                ColoredBox(
                                  color: Colors.black45,
                                  child: Center(
                                    child: Text(
                                      '+${photos.length - 4}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 24,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    p.customerTitle,
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(fontWeight: FontWeight.w900),
                  ),
                ),
                Text(
                  formatRm(p.price),
                  style: const TextStyle(
                    color: DesignTokens.studioYellow,
                    fontWeight: FontWeight.w900,
                    fontSize: 26,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              p.description,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 17,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _PackageRating(
                  key: ValueKey(p.id),
                  packageId: p.id,
                  firestore: widget.firestore,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.schedule, color: Colors.white70),
                    const SizedBox(width: 4),
                    Text(
                      '${formatHours(p.durationHours)} hours',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.location_on_outlined, color: Colors.white70),
                    SizedBox(width: 4),
                    Text('Miri', style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            WhiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'What’s included',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.w900,
                      fontSize: 24,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final item in p.included)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          const CircleAvatar(
                            radius: 14,
                            backgroundColor: DesignTokens.studioYellow,
                            child: Icon(
                              Icons.check,
                              size: 16,
                              color: DesignTokens.cardText,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              item,
                              style: const TextStyle(
                                color: DesignTokens.cardText,
                                fontSize: 17,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            _PackageReviews(
              key: ValueKey('reviews-${p.id}'),
              packageId: p.id,
              firestore: widget.firestore,
            ),
          ],
        );
      },
    );
  }
}

class _PackageRating extends StatefulWidget {
  const _PackageRating({super.key, required this.packageId, this.firestore});
  final String packageId;
  final FirebaseFirestore? firestore;

  @override
  State<_PackageRating> createState() => _PackageRatingState();
}

class _PackageRatingState extends State<_PackageRating> {
  late final db =
      widget.firestore ??
      (Firebase.apps.isEmpty ? null : FirebaseFirestore.instance);
  late final reviews = db
      ?.collection('reviews')
      .where('packageId', isEqualTo: widget.packageId)
      .snapshots();

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: reviews,
    builder: (context, snapshot) {
      var label = '...';
      if (snapshot.hasError || reviews == null) {
        label = 'Ratings unavailable';
      } else if (snapshot.hasData) {
        final ratings = snapshot.data!.docs
            .map((doc) => doc.data()['rating'])
            .whereType<num>()
            .where((r) => r >= 1 && r <= 5 && r == r.round())
            .toList();
        label = ratings.isEmpty
            ? 'No ratings yet'
            : '${(ratings.reduce((a, b) => a + b) / ratings.length).toStringAsFixed(1)} (${ratings.length})';
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star, color: DesignTokens.studioYellow),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(color: Colors.white70)),
        ],
      );
    },
  );
}

/// Shows the reviews the studio chose to show publicly for this package,
/// newest first, with the studio's reply. Reviews without any written
/// feedback only count towards the star rating above.
class _PackageReviews extends StatefulWidget {
  const _PackageReviews({super.key, required this.packageId, this.firestore});
  final String packageId;
  final FirebaseFirestore? firestore;

  /// Most reviews listed on the page.
  static const maxShown = 10;

  @override
  State<_PackageReviews> createState() => _PackageReviewsState();
}

class _PackageReviewsState extends State<_PackageReviews> {
  late final db =
      widget.firestore ??
      (Firebase.apps.isEmpty ? null : FirebaseFirestore.instance);
  late final reviews = db
      ?.collection('reviews')
      .where('packageId', isEqualTo: widget.packageId)
      .snapshots();

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: reviews,
    builder: (context, snapshot) {
      final docs = snapshot.data?.docs;
      if (docs == null) return const SizedBox.shrink();
      final shown =
          <({int rating, String text, String? reply, DateTime? at})>[];
      for (final doc in docs) {
        final data = doc.data();
        final rating = data['rating'];
        if (rating is! num ||
            rating < 1 ||
            rating > 5 ||
            rating != rating.round()) {
          continue;
        }
        if (data['isPublic'] == false) continue;
        final text = (data['review'] as String?)?.trim() ?? '';
        final reply = (data['adminReply'] as String?)?.trim();
        if (text.isEmpty && (reply == null || reply.isEmpty)) continue;
        final created = data['createdAt'];
        shown.add((
          rating: rating.toInt(),
          text: text,
          reply: reply == null || reply.isEmpty ? null : reply,
          at: created is Timestamp ? created.toDate() : null,
        ));
      }
      if (shown.isEmpty) return const SizedBox.shrink();
      shown.sort((a, b) {
        if (a.at == null) return b.at == null ? 0 : 1;
        if (b.at == null) return -1;
        return b.at!.compareTo(a.at!);
      });
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: WhiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Reviews',
                style: TextStyle(
                  color: DesignTokens.cardText,
                  fontWeight: FontWeight.w900,
                  fontSize: 24,
                ),
              ),
              for (final r in shown.take(_PackageReviews.maxShown)) ...[
                const SizedBox(height: 12),
                Semantics(
                  label: 'Rated ${r.rating} out of 5 stars',
                  excludeSemantics: true,
                  child: Row(
                    children: [
                      for (var i = 1; i <= 5; i++)
                        Icon(
                          Icons.star,
                          size: 18,
                          color: i <= r.rating
                              ? DesignTokens.studioYellow
                              : const Color(0xFFBDBDBD),
                        ),
                      if (r.at != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          formatReviewDate(r.at!),
                          style: const TextStyle(
                            color: Color(0xFF858585),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (r.text.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '"${r.text}"',
                    style: const TextStyle(
                      color: DesignTokens.cardText,
                      fontSize: 16,
                      height: 1.4,
                    ),
                  ),
                ],
                if (r.reply != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF2BF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Reply from Blackbox Studio: ${r.reply}',
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      );
    },
  );
}
