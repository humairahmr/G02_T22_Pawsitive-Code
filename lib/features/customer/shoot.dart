import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart' show formatRm;
import '../admin/models/studio_package.dart';
import 'studio_photo.dart';

extension PackageLabel on StudioPackage {
  String get customerTitle => switch (name) {
    'Wedding Classic' => 'Wedding',
    'Maternity Glow' => 'Maternity',
    'Pre-Wed Story' => 'Pre-wedding',
    'Graduation Day' => 'Convocation',
    _ => name,
  };
}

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
  final promo = shoot == null;
  final packages = shoot?.packages ?? <StudioPackage>[];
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
                    shoot?.title ?? earlyBirdTitle,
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
            if (promo) ...[
              const Text(
                '10 promotional slots announced for 2027. Editing and digital copies included. Confirm availability with the studio before booking.',
                style: TextStyle(color: Colors.white),
              ),
              for (final offer in earlyBirdOffers)
                Card(
                  color: Colors.white,
                  child: ListTile(
                    leading: Image.asset(
                      'assets/image/early_${offer.$3}.jpg',
                      width: 44,
                      fit: BoxFit.contain,
                    ),
                    title: Text(
                      offer.$1,
                      style: const TextStyle(color: DesignTokens.cardText),
                    ),
                    trailing: Text(
                      'RM${offer.$2}',
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onTap: () => showDialog<void>(
                      context: sheet,
                      builder: (dialog) => Dialog(
                        child: InkWell(
                          onTap: () => Navigator.pop(dialog),
                          child: Image.asset(
                            'assets/image/early_${offer.$3}.jpg',
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ] else ...[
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
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    'Ask Blackbox Studio for a ${shoot.title.toLowerCase()} quote and available dates.',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: DesignTokens.studioYellow,
                foregroundColor: DesignTokens.cardText,
              ),
              onPressed: () async {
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
                      content: SelectableText(
                        'https://blackboxstudio.wasap.my/',
                      ),
                    ),
                  );
                }
              },
              child: Text(
                promo
                    ? 'Check availability on WhatsApp'
                    : 'Request a quote on WhatsApp',
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (id != null && context.mounted) context.push('/customer/packages/$id');
}
