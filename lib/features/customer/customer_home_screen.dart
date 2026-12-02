import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/customer_session.dart';
import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/admin_offers_screen.dart';
import '../admin/models/payment_review.dart' show formatDateTime;
import 'customer_calendar.dart';
import 'customer_contact_sheet.dart';
import 'models/my_booking.dart';

class CustomerHomeScreen extends StatefulWidget {
  const CustomerHomeScreen({
    super.key,
    this.username = 'Username',
    this.avatarInitial = 'D',
  });

  final String username;
  final String avatarInitial;

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  static const _categories = [
    ('Wedding', Icons.favorite, Color(0xFF786256), Color(0xFF352C29)),
    ('Maternity', Icons.child_friendly, Color(0xFF7C8B6B), Color(0xFF3B4A3C)),
    ('Graduation', Icons.school, Color(0xFF5C7882), Color(0xFF283D49)),
  ];

  final _bannerController = PageController(viewportFraction: 1);
  int _currentBanner = 0;

  @override
  void initState() {
    super.initState();
    studioRepository.addListener(_syncBannerPage);
  }

  void _syncBannerPage() {
    final promotions = studioRepository.promotions;
    if (_currentBanner >= promotions.length) {
      _currentBanner = 0;
      if (_bannerController.hasClients) _bannerController.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    studioRepository.removeListener(_syncBannerPage);
    _bannerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) {
        final promotions = studioRepository.promotions;
        final liveOffers = studioRepository.liveOffers;
        final currentBanner = promotions.isEmpty
            ? 0
            : _currentBanner.clamp(0, promotions.length - 1);
        final sessionUser = CustomerSession.instance.isAuthenticated
            ? CustomerSession.instance.currentUser
            : null;
        final displayName = (sessionUser?.name?.trim().isNotEmpty ?? false)
            ? sessionUser!.name!.trim()
            : widget.username;
        final avatarLetter = displayName.isEmpty
            ? 'G'
            : displayName.substring(0, 1).toUpperCase();
        return Scaffold(
          backgroundColor: DesignTokens.background,
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Good morning, $displayName!',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.white,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'Capture your moments',
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontSize: 34,
                            ),
                          ),
                        ],
                      ),
                    ),
                    CircleAvatar(
                      radius: 34,
                      backgroundColor: DesignTokens.studioYellow,
                      foregroundColor: DesignTokens.cardText,
                      child: Text(
                        avatarLetter,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: DesignTokens.cardText,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                if (promotions.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  SizedBox(
                    height: 164,
                    child: PageView.builder(
                      controller: _bannerController,
                      itemCount: promotions.length,
                      onPageChanged: (index) {
                        setState(() {
                          _currentBanner = index;
                        });
                      },
                      itemBuilder: (context, index) {
                        final promotion = promotions[index];
                        return _PromotionCarouselCard(
                          title: promotion.offer == null
                              ? promotion.title
                              : '${promotion.title} · ${promotion.offer}',
                          icon: promotion.icon,
                          startColor: promotion.startColor,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var index = 0; index < promotions.length; index++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: index == currentBanner ? 18 : 8,
                          height: 8,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: index == currentBanner
                                ? DesignTokens.studioYellow
                                : Colors.white54,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 30),
                Text(
                  'Book for photoshoots',
                  style: theme.textTheme.titleLarge?.copyWith(fontSize: 28),
                ),
                const SizedBox(height: 16),
                Row(
                  children: List.generate(_categories.length * 2 - 1, (index) {
                    if (index.isOdd) return const SizedBox(width: 12);
                    final category = _categories[index ~/ 2];
                    return Expanded(
                      child: _PhotoCategoryCard(
                        title: category.$1,
                        icon: category.$2,
                        startColor: category.$3,
                        endColor: category.$4,
                        onTap: () => context.go(
                          '/customer/booking?category=${Uri.encodeQueryComponent(category.$1)}',
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 28),
                CustomerCalendar(
                  initialDate: DateTime(2026, 10, 8),
                  compact: true,
                  onDateSelected: (date) => context.go(
                    '/customer/calendar?date=${date.toIso8601String()}',
                  ),
                ),
                const SizedBox(height: 22),
                if (liveOffers.isEmpty)
                  Card(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.local_offer_outlined,
                            color: DesignTokens.cardText,
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'No active promos right now. Browse our packages anytime.',
                              style: TextStyle(color: DesignTokens.cardText),
                            ),
                          ),
                          TextButton(
                            onPressed: () => context.go('/customer/explore'),
                            child: const Text('Explore'),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final offer in liveOffers) ...[
                    _LiveOfferBanner(offer: offer),
                    const SizedBox(height: 12),
                  ],
                const SizedBox(height: 12),
                Card(
                  color: Colors.white,
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: DesignTokens.studioYellow,
                      foregroundColor: DesignTokens.cardText,
                      child: Icon(Icons.support_agent_outlined),
                    ),
                    title: const Text(
                      'Contact studio',
                      style: TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: const Text(
                      'Call, WhatsApp, or email the photographer',
                      style: TextStyle(color: Color(0xFF858585)),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right,
                      color: DesignTokens.cardText,
                    ),
                    onTap: () => showContactStudioSheet(context),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PromotionCarouselCard extends StatelessWidget {
  const _PromotionCarouselCard({
    required this.title,
    required this.icon,
    required this.startColor,
  });

  final String title;
  final IconData icon;
  final Color startColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [startColor, const Color(0xFF1E2320)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Stack(
        children: [
          Positioned(
            right: 24,
            bottom: 8,
            child: Icon(
              icon,
              size: 130,
              color: Colors.white.withValues(alpha: 0.12),
            ),
          ),
          Positioned(
            left: 16,
            top: 16,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF17120E),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: Colors.white, letterSpacing: 1.4),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoCategoryCard extends StatelessWidget {
  const _PhotoCategoryCard({
    required this.title,
    required this.icon,
    required this.startColor,
    required this.endColor,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final Color startColor;
  final Color endColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: startColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          height: 142,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [startColor, endColor],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -8,
                top: 10,
                child: Icon(
                  icon,
                  size: 82,
                  color: Colors.white.withValues(alpha: 0.18),
                ),
              ),
              Positioned(
                left: 12,
                right: 4,
                bottom: 12,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveOfferBanner extends StatelessWidget {
  const _LiveOfferBanner({required this.offer});

  final StudioOffer offer;

  @override
  Widget build(BuildContext context) {
    final pkg = resolvePackage(
      studioRepository.packages,
      id: offer.packageId,
      category: offer.appliesTo,
    );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: DesignTokens.alertPink,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  offer.name,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: DesignTokens.cardText, fontSize: 22),
                ),
                const SizedBox(height: 4),
                Text(
                  '${offer.discountLabel} · ${offer.appliesTo}',
                  style: const TextStyle(
                    color: DesignTokens.cardText,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Valid until ${formatDateTime(offer.closes)} · Paid in full when you book',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: DesignTokens.cardText,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => studioRepository.toggleSavedOffer(offer.id),
            tooltip: studioRepository.isOfferSaved(offer.id)
                ? 'Remove saved promo'
                : 'Save promo',
            color: DesignTokens.cardText,
            icon: Icon(
              studioRepository.isOfferSaved(offer.id)
                  ? Icons.favorite
                  : Icons.favorite_border,
            ),
          ),
          IconButton(
            onPressed: () => context.go('/customer/packages/${pkg.id}'),
            tooltip: 'View offer package',
            color: DesignTokens.cardText,
            icon: const Icon(Icons.chevron_right, size: 30),
          ),
        ],
      ),
    );
  }
}
