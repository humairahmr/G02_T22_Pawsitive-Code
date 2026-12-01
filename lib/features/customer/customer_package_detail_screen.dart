import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart' show formatRm;
import '../admin/models/studio_package.dart';
import 'customer_widgets.dart';

class CustomerPackageDetailScreen extends StatefulWidget {
  const CustomerPackageDetailScreen({
    super.key,
    required this.package,
    this.onBook,
  });

  final StudioPackage package;
  final VoidCallback? onBook;

  @override
  State<CustomerPackageDetailScreen> createState() =>
      _CustomerPackageDetailScreenState();
}

class _CustomerPackageDetailScreenState
    extends State<CustomerPackageDetailScreen> {
  bool _favourite = false;

  Widget _tile({String? text}) => Expanded(
    child: AspectRatio(
      aspectRatio: 1,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          color: const Color(0xFF4A4640),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Center(
          child: text == null
              ? const Icon(
                  Icons.photo_camera_outlined,
                  color: Colors.white38,
                  size: 20,
                )
              : Text(
                  text,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
      ),
    ),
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
                tooltip: 'Save',
                onPressed: () => setState(() => _favourite = !_favourite),
                icon: Icon(_favourite ? Icons.favorite : Icons.favorite_border),
              ),
              IconButton.filledTonal(
                tooltip: 'Share',
                onPressed: () => showSoon(context, 'Sharing'),
                icon: const Icon(Icons.share_outlined),
              ),
            ],
          ),
          bottom: CustomerBottomBar(
            label: 'Total',
            value: formatRm(p.price),
            buttonLabel: 'Book this package',
            onPressed: widget.onBook,
          ),
          children: [
            // TODO: replace placeholders with the package photos
            Container(
              height: 280,
              decoration: BoxDecoration(
                color: const Color(0xFF4A4640),
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Center(
                child: Icon(Icons.photo_camera_outlined, color: Colors.white38),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _tile(),
                _tile(),
                _tile(),
                _tile(text: '+12'),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    p.name,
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
                // Rating is a placeholder until reviews are connected.
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.star, color: DesignTokens.studioYellow),
                    SizedBox(width: 4),
                    Text('4.8 (86)', style: TextStyle(color: Colors.white70)),
                  ],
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
          ],
        );
      },
    );
  }
}
