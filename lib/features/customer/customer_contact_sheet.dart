import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import 'customer_widgets.dart';

Future<void> showContactStudioSheet(BuildContext context) async {
  final contact = studioRepository.studioContact;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(DesignTokens.cardRadius),
      ),
    ),
    builder: (sheetContext) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Contact ${contact.studioName}',
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                  color: DesignTokens.cardText,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Reach out directly for session questions or rescheduling.',
                style: TextStyle(color: mutedText),
              ),
              const SizedBox(height: 16),
              _ContactOptionTile(
                icon: Icons.phone_outlined,
                title: 'Call studio',
                subtitle: contact.phone,
                onTap: () => _launchExternal(
                  sheetContext,
                  Uri(
                    scheme: 'tel',
                    path: contact.phone.replaceAll(RegExp(r'[\s-]'), ''),
                  ),
                ),
              ),
              _ContactOptionTile(
                icon: Icons.chat_outlined,
                title: 'WhatsApp',
                subtitle: contact.whatsapp,
                onTap: () {
                  final digits = contact.whatsapp.replaceAll(
                    RegExp(r'[^0-9]'),
                    '',
                  );
                  _launchExternal(
                    sheetContext,
                    Uri.parse('https://wa.me/$digits'),
                  );
                },
              ),
              _ContactOptionTile(
                icon: Icons.email_outlined,
                title: 'Email',
                subtitle: contact.email,
                onTap: () => _launchExternal(
                  sheetContext,
                  Uri(scheme: 'mailto', path: contact.email),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _launchExternal(BuildContext context, Uri uri) async {
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No app on this device can open that contact link.'),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the contact app. Please try again.'),
        ),
      );
    }
  }
}

class _ContactOptionTile extends StatelessWidget {
  const _ContactOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: DesignTokens.studioYellow,
        foregroundColor: DesignTokens.cardText,
        child: Icon(icon),
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: DesignTokens.cardText,
          fontWeight: FontWeight.bold,
        ),
      ),
      subtitle: Text(subtitle, style: const TextStyle(color: mutedText)),
      trailing: const Icon(Icons.open_in_new, color: DesignTokens.cardText),
      onTap: onTap,
    );
  }
}
