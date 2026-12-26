import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart' show formatRm;
import '../admin/models/studio_package.dart';
import '../../core/widgets/back_navigation.dart';
import 'customer_widgets.dart';
import 'studio_photo.dart';

extension PackageLabel on StudioPackage {
  String get customerTitle => customerPackageTitle(name);
}

String customerPackageTitle(String name) => switch (name) {
  'Wedding Classic' => 'Wedding',
  'Maternity Glow' => 'Maternity',
  'Pre-Wed Story' => 'Pre-wedding',
  'Graduation Day' => 'Convocation',
  _ => name,
};

enum Shoot {
  wedding('Wedding', 'Wedding', StudioPhoto.wedding, Icons.favorite, 'wedding'),
  preWedding(
    'Pre-wedding',
    'Wedding',
    StudioPhoto.preWedding,
    Icons.favorite_outline,
    'pre-wed|prewed|pre wedding',
  ),
  registration(
    'Marriage registration (ROM)',
    'Wedding',
    StudioPhoto.rom,
    Icons.edit_document,
    'register of marriage|marriage registration|rom|registry',
  ),
  engagement(
    'Engagement',
    'Wedding',
    StudioPhoto.engagement,
    Icons.diamond_outlined,
    'engagement|tunang',
  ),
  maternity(
    'Maternity',
    'Family',
    StudioPhoto.maternity,
    Icons.child_friendly,
    'maternity',
  ),
  convocation(
    'Convocation',
    'Convocation',
    StudioPhoto.convocation,
    Icons.school,
    'convocation|graduation|convo',
  ),
  portrait(
    'Portrait',
    'Portrait',
    StudioPhoto.portrait,
    Icons.portrait,
    'portrait|headshot',
  ),
  event(
    'Event',
    'Event',
    StudioPhoto.event,
    Icons.celebration_outlined,
    'event|events|concert',
  ),
  family(
    'Family photoshoot',
    'Family',
    StudioPhoto.party,
    Icons.groups,
    'family',
  );

  const Shoot(this.title, this.group, this.photo, this.icon, this.aliases);
  final String title, group, aliases;
  final StudioPhoto photo;
  final IconData icon;

  static Shoot? fromLabel(String label) {
    final key = label.trim().toLowerCase();
    for (final shoot in values) {
      if (shoot.title.toLowerCase() == key ||
          shoot.aliases.split('|').contains(key)) {
        return shoot;
      }
    }
    return null;
  }

  static Shoot forPackage(StudioPackage p) {
    final name = p.name.toLowerCase();
    for (final service in [
      event,
      registration,
      engagement,
      preWedding,
      maternity,
      convocation,
      family,
      portrait,
    ]) {
      if (service.aliases
          .split('|')
          .any(
            (word) => RegExp(
              '(?:^| )$word'
              r'(?: |$)',
            ).hasMatch(name),
          )) {
        return service;
      }
    }
    return switch (p.category) {
      PackageCategory.wedding => wedding,
      PackageCategory.preWed => preWedding,
      PackageCategory.maternity => maternity,
      PackageCategory.graduation => convocation,
    };
  }

  List<StudioPackage> get packages => studioRepository.visiblePackages
      .where((p) => forPackage(p) == this)
      .toList();
  bool matches(String query) => [
    title,
    ...aliases.split('|'),
    for (final p in packages) p.customerTitle,
  ].any((s) => s.toLowerCase().contains(query.trim().toLowerCase()));
}

const earlyBirdTitle = '2027 Wedding Early Bird';
const earlyBirdOffers = [
  ('Full wedding package', 999, 'full'),
  ('Pre-wedding', 250, 'pre'),
  ('Akad Nikah + Outdoor', 350, 'akad'),
];

Future<void> showShoot(BuildContext context, [Shoot? shoot]) async {
  if (shoot == null) {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(MaterialPageRoute(builder: (_) => const _EarlyBirdDetails()));
    return;
  }
  final packages = shoot.packages;
  final id = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: DesignTokens.background,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    shoot.title,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(color: Colors.white),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(sheet),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 180,
                child: InkWell(
                  onTap: () => showDialog<void>(
                    context: sheet,
                    builder: (dialog) => Dialog(
                      backgroundColor: Colors.black,
                      child: InteractiveViewer(
                        child: shoot.photo.image(shoot.icon, full: true),
                      ),
                    ),
                  ),
                  child: shoot.photo.image(shoot.icon),
                ),
              ),
            ),
            for (final p in packages)
              Card(
                margin: const EdgeInsets.only(top: 16),
                color: Colors.white,
                child: ListTile(
                  title: Text(
                    p.customerTitle,
                    style: const TextStyle(color: DesignTokens.cardText),
                  ),
                  subtitle: Text(
                    'Regular price · ${formatRm(p.price)}',
                    style: const TextStyle(color: DesignTokens.cardText),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: DesignTokens.cardText,
                  ),
                  onTap: () => Navigator.pop(sheet, p.id),
                ),
              ),
            if (shoot == Shoot.wedding || shoot == Shoot.preWedding)
              TextButton(
                onPressed: () => showShoot(sheet),
                child: const Text(
                  earlyBirdTitle,
                  style: TextStyle(color: DesignTokens.studioYellow),
                ),
              ),
            if (packages.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  'No packages available for online booking yet.',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  if (id != null && context.mounted) context.push('/customer/packages/$id');
}

Future<void> _contactStudio(BuildContext sheet) async {
  try {
    if (await launchUrl(
      Uri.parse('https://blackboxstudio.wasap.my/'),
      mode: LaunchMode.externalApplication,
    )) {
      return;
    }
  } catch (_) {}
  if (sheet.mounted) {
    showDialog<void>(
      context: sheet,
      builder: (ctx) => const AlertDialog(
        title: Text('Contact Blackbox Studio'),
        content: SelectableText('https://blackboxstudio.wasap.my/'),
      ),
    );
  }
}

class _EarlyBirdDetails extends StatefulWidget {
  const _EarlyBirdDetails();
  @override
  State<_EarlyBirdDetails> createState() => _EarlyBirdDetailsState();
}

class _EarlyBirdDetailsState extends State<_EarlyBirdDetails> {
  final controller = PageController();
  int current = 0;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void move(int step) => controller.animateToPage(
    (current + step) % earlyBirdOffers.length,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) {
    final offer = earlyBirdOffers[current];
    final price = 'RM${offer.$2}';
    final size = MediaQuery.sizeOf(context);
    final height = ((size.width - 48) * 1.25)
        .clamp(0.0, size.height * .54)
        .toDouble();
    return CustomerPage(
      header: ScreenHeader(
        title: 'Details',
        fallbackLocation: '/customer/explore',
        onBack: () => Navigator.pop(context),
      ),
      bottom: CustomerBottomBar(
        label: 'Promo price',
        value: price,
        buttonLabel: 'Check availability',
        onPressed: () => _contactStudio(context),
      ),
      children: [
        SizedBox(
          height: height,
          child: PageView.builder(
            controller: controller,
            itemCount: earlyBirdOffers.length,
            onPageChanged: (i) => setState(() => current = i),
            itemBuilder: (context, i) {
              final item = earlyBirdOffers[i];
              final asset = 'assets/image/early_${item.$3}.jpg';
              return Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: GestureDetector(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (dialog) => Dialog(
                        backgroundColor: Colors.black,
                        child: Stack(
                          children: [
                            InteractiveViewer(
                              child: Image.asset(asset, fit: BoxFit.contain),
                            ),
                            Positioned(
                              right: 4,
                              top: 4,
                              child: IconButton.filled(
                                tooltip: 'Close',
                                onPressed: () => Navigator.pop(dialog),
                                icon: const Icon(Icons.close),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    child: Image.asset(
                      asset,
                      fit: BoxFit.contain,
                      semanticLabel: item.$1,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous offer',
              onPressed: () => move(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            for (int i = 0; i < earlyBirdOffers.length; i++)
              Container(
                width: i == current ? 18 : 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: i == current
                      ? DesignTokens.studioYellow
                      : Colors.white54,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            IconButton(
              tooltip: 'Next offer',
              onPressed: () => move(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                offer.$1,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              price,
              style: const TextStyle(
                color: DesignTokens.studioYellow,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          '2027 Wedding Early Bird · 10 slots announced. Check remaining dates with the studio on WhatsApp.',
          style: TextStyle(color: Colors.white70, fontSize: 16, height: 1.4),
        ),
        const SizedBox(height: 18),
        WhiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'What’s included',
                style: TextStyle(
                  color: DesignTokens.cardText,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final label in ['Photo editing', 'Digital copies'])
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        radius: 13,
                        backgroundColor: DesignTokens.studioYellow,
                        child: Icon(
                          Icons.check,
                          size: 16,
                          color: DesignTokens.cardText,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        label,
                        style: const TextStyle(
                          color: DesignTokens.cardText,
                          fontSize: 16,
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
  }
}
