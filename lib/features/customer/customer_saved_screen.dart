import 'shoot.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart' show formatRm;
import '../admin/models/studio_package.dart';
import 'customer_widgets.dart';

class CustomerSavedScreen extends StatelessWidget {
  const CustomerSavedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) {
        final savedPackages = studioRepository.visiblePackages
            .where((p) => studioRepository.isPackageSaved(p.id))
            .toList();
        final savedOffers = studioRepository.liveOffers
            .where((o) => studioRepository.isOfferSaved(o.id))
            .toList();
        final isEmpty = savedPackages.isEmpty && savedOffers.isEmpty;

        return CustomerPage(
          title: 'Saved',
          fallbackLocation: '/customer/profile',
          children: [
            if (isEmpty)
              WhiteCard(
                child: Column(
                  children: [
                    const Icon(
                      Icons.favorite_border,
                      size: 40,
                      color: mutedText,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No saved items yet',
                      style: TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Tap the heart on any package or promo to keep it here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: mutedText),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: DesignTokens.studioYellow,
                        foregroundColor: DesignTokens.cardText,
                      ),
                      onPressed: () => context.go('/customer/explore'),
                      child: const Text('Explore packages'),
                    ),
                  ],
                ),
              )
            else ...[
              for (final pkg in savedPackages) ...[
                _SavedPackageTile(
                  package: pkg,
                  onTap: () => context.go('/customer/packages/${pkg.id}'),
                  onRemove: () => studioRepository.toggleSavedPackage(pkg.id),
                ),
                const SizedBox(height: 12),
              ],
              for (final offer in savedOffers) ...[
                WhiteCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      offer.name,
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      '${offer.discountLabel} · Paid in full when you book',
                      style: const TextStyle(color: mutedText),
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove saved promo',
                      icon: const Icon(Icons.favorite, color: customerRed),
                      onPressed: () =>
                          studioRepository.toggleSavedOffer(offer.id),
                    ),
                    onTap: () => context.go('/customer/explore'),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ],
          ],
        );
      },
    );
  }
}

class _SavedPackageTile extends StatelessWidget {
  const _SavedPackageTile({
    required this.package,
    required this.onTap,
    required this.onRemove,
  });

  final StudioPackage package;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      package.customerTitle,
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${package.category.label} · ${formatRm(package.price)}',
                      style: const TextStyle(color: mutedText),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove from saved',
                onPressed: onRemove,
                icon: const Icon(Icons.favorite, color: customerRed),
              ),
              const Icon(Icons.chevron_right, color: mutedText),
            ],
          ),
        ),
      ),
    );
  }
}
