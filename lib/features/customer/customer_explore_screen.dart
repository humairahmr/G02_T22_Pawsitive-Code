import 'shoot.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import 'models/my_booking.dart';
import 'studio_photo.dart';

class CustomerExploreScreen extends StatefulWidget {
  const CustomerExploreScreen({super.key});

  @override
  State<CustomerExploreScreen> createState() => _CustomerExploreScreenState();
}

class _CustomerExploreScreenState extends State<CustomerExploreScreen> {
  static const _filters = [
    'ALL',
    'Wedding',
    'Family',
    'Convocation',
    'Portrait',
    'Event',
  ];
  final _searchController = TextEditingController();
  String _selectedFilter = 'ALL';
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) {
        final liveOffers = studioRepository.liveOffers;
        final visibleStyles = Shoot.values
            .where(
              (style) =>
                  (_selectedFilter == 'ALL' ||
                      style.group == _selectedFilter) &&
                  style.matches(_searchQuery),
            )
            .toList();
        return Scaffold(
          backgroundColor: DesignTokens.background,
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 30),
              children: [
                Text(
                  'Explore',
                  style: theme.textTheme.displayLarge,
                ),
                Text(
                  'Find your style with us!',
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 16),
                Card(
                  color: DesignTokens.alertPink,
                  child: ListTile(
                    leading: const Icon(
                      Icons.local_offer_outlined,
                      color: DesignTokens.cardText,
                    ),
                    title: const Text(
                      earlyBirdTitle,
                      style: TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: const Text(
                      'View 3 offers from RM250',
                      style: TextStyle(color: DesignTokens.cardText),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right,
                      color: DesignTokens.cardText,
                    ),
                    onTap: () => showShoot(context),
                  ),
                ),
                if (liveOffers.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  for (final offer in liveOffers) ...[
                    Card(
                      color: DesignTokens.alertPink,
                      child: ListTile(
                        leading: const Icon(
                          Icons.local_offer_outlined,
                          color: DesignTokens.cardText,
                        ),
                        title: Text(
                          '${offer.name} · ${offer.discountLabel}',
                          style: const TextStyle(
                            color: DesignTokens.cardText,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          'Paid in full when you book',
                          style: TextStyle(color: DesignTokens.cardText),
                        ),
                        trailing: IconButton(
                          tooltip: studioRepository.isOfferSaved(offer.id)
                              ? 'Remove saved promo'
                              : 'Save promo',
                          icon: Icon(
                            studioRepository.isOfferSaved(offer.id)
                                ? Icons.favorite
                                : Icons.favorite_border,
                            color: DesignTokens.cardText,
                          ),
                          onPressed: () =>
                              studioRepository.toggleSavedOffer(offer.id),
                        ),
                        onTap: () {
                          final pkg = resolvePackage(
                            studioRepository.packages,
                            id: offer.packageId,
                            category: offer.appliesTo,
                          );
                          if (pkg == null) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'No packages are currently available.',
                                  ),
                                ),
                              );
                            return;
                          }
                          context.go('/customer/packages/${pkg.id}');
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
                const SizedBox(height: 20),
                _ExploreSearchBar(
                  controller: _searchController,
                  fallbackLocation: '/customer/home',
                  onChanged: (value) => setState(() => _searchQuery = value),
                  onClear: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final filter in _filters)
                      _ExploreFilterChip(
                        label: filter,
                        selected: _selectedFilter == filter,
                        onTap: () => setState(() => _selectedFilter = filter),
                      ),
                  ],
                ),
                const SizedBox(height: 26),
                if (visibleStyles.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'No photoshoots match your search.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columnCount = constraints.maxWidth >= 900 ? 4 : 2;
                      final columns = List.generate(
                        columnCount,
                        (_) => <Widget>[],
                      );
                      for (
                        var index = 0;
                        index < visibleStyles.length;
                        index++
                      ) {
                        final style = visibleStyles[index];
                        columns[index % columnCount].add(
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: _ExploreStyleCard(
                              style: style,
                              height: index.isEven ? 260 : 200,
                              onTap: () => showShoot(context, style),
                            ),
                          ),
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var index = 0; index < columns.length; index++)
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: index == columns.length - 1 ? 0 : 14,
                                ),
                                child: Column(children: columns[index]),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ExploreSearchBar extends StatelessWidget {
  const _ExploreSearchBar({
    required this.controller,
    required this.fallbackLocation,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String fallbackLocation;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(30),
      child: SizedBox(
        height: 60,
        child: Row(
          children: [
            const SizedBox(width: 18),
            AppBackButton(
              fallbackLocation: fallbackLocation,
              icon: Icons.arrow_back,
              color: const Color(0xFF4A4650),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(color: DesignTokens.cardText),
                decoration: InputDecoration(
                  hintText: 'Search photoshoots and packages',
                  hintStyle: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: const Color(0xFF4A4650)),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
            IconButton(
              onPressed: onClear,
              tooltip: 'Clear search',
              icon: const Icon(Icons.close, color: Color(0xFF4A4650)),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

class _ExploreFilterChip extends StatelessWidget {
  const _ExploreFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? DesignTokens.studioYellow : Colors.white,
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 49, minHeight: 49),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: DesignTokens.cardText,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExploreStyleCard extends StatelessWidget {
  const _ExploreStyleCard({
    required this.style,
    required this.height,
    required this.onTap,
  });

  final Shoot style;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const [Color(0xFF786256), Color(0xFF352C29)].last,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: const [Color(0xFF786256), Color(0xFF352C29)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Stack(
            children: [
              StudioPhotoBackground(style.photo, style.icon),
              Positioned(
                left: 14,
                right: 12,
                bottom: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      style.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      style.packages.isEmpty
                          ? 'View photoshoot'
                          : 'View packages',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
