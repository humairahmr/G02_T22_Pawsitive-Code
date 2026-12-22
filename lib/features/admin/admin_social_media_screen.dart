import 'package:flutter/material.dart';

import '../../core/domain/validators.dart';
import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';

// ─── Data model ──────────────────────────────────────────────────────────────

class SocialLink {
  SocialLink({
    required this.id,
    required this.app,
    required this.handle,
    this.isPublic = true,
  });

  final String id;
  String app;
  String handle;
  bool isPublic;

  /// Returns a sanitised URL for the link.
  String get url {
    final h = handle.trim();
    return switch (app) {
      'Instagram' =>
        h.startsWith('http')
            ? h
            : 'https://www.instagram.com/${h.replaceAll('@', '')}',
      'Facebook' => h.startsWith('http') ? h : 'https://www.facebook.com/$h',
      'WhatsApp' => 'https://wa.me/${h.replaceAll(RegExp(r'[^0-9]'), '')}',
      'YouTube' => h.startsWith('http') ? h : 'https://www.youtube.com/$h',
      'X' =>
        h.startsWith('http') ? h : 'https://x.com/${h.replaceAll('@', '')}',
      'LinkedIn' => h.startsWith('http') ? h : 'https://www.linkedin.com/in/$h',
      'Telegram' =>
        h.startsWith('http') ? h : 'https://t.me/${h.replaceAll('@', '')}',
      'Threads' =>
        h.startsWith('http')
            ? h
            : 'https://www.threads.net/@${h.replaceAll('@', '')}',
      'Website' => h.startsWith('http') ? h : 'https://$h',
      _ => h,
    };
  }

  /// Single letter for the avatar circle.
  String get initial => app.isEmpty ? '?' : app[0].toUpperCase();

  Map<String, Object?> toJson() => {
    'id': id,
    'app': app,
    'handle': handle,
    'isPublic': isPublic,
  };

  factory SocialLink.fromJson(Map<String, Object?> json) => SocialLink(
    id: json['id'] as String? ?? 'sl-${DateTime.now().microsecondsSinceEpoch}',
    app: json['app'] as String? ?? 'Other',
    handle: json['handle'] as String? ?? '',
    isPublic: json['isPublic'] as bool? ?? true,
  );
}

// ─── Global store ─────────────────────────────────────────────────────────────

class SocialLinkStore extends ChangeNotifier {
  static final SocialLinkStore instance = SocialLinkStore._();
  SocialLinkStore._();

  final List<SocialLink> _links = [
    SocialLink(
      id: 'sl1',
      app: 'Instagram',
      handle: '@blackboxstudioo',
      isPublic: true,
    ),
    SocialLink(
      id: 'sl2',
      app: 'Facebook',
      handle: 'https://www.facebook.com/share/1RA8uTsyYR/',
      isPublic: true,
    ),
    SocialLink(
      id: 'sl3',
      app: 'WhatsApp',
      handle: '+60 12-345 6789',
      isPublic: false,
    ),
    SocialLink(
      id: 'sl4',
      app: 'Website',
      handle: 'https://yourbusiness.com',
      isPublic: false,
    ),
  ];

  List<SocialLink> get links => List.unmodifiable(_links);
  List<SocialLink> get publicLinks => _links.where((l) => l.isPublic).toList();

  void add(SocialLink link) {
    _links.add(link);
    notifyListeners();
  }

  void update(String id, {String? app, String? handle, bool? isPublic}) {
    final idx = _links.indexWhere((l) => l.id == id);
    if (idx < 0) return;
    if (app != null) _links[idx].app = app;
    if (handle != null) _links[idx].handle = handle;
    if (isPublic != null) _links[idx].isPublic = isPublic;
    notifyListeners();
  }

  void remove(String id) {
    _links.removeWhere((l) => l.id == id);
    notifyListeners();
  }

  void replaceAll(List<SocialLink> links) {
    _links
      ..clear()
      ..addAll(links);
    notifyListeners();
  }
}

// ─── App options ─────────────────────────────────────────────────────────────

const _quickApps = ['YouTube', 'X', 'LinkedIn', 'Telegram', 'Threads', 'Other'];
// ignore: unused_element
const _allApps = [
  'Instagram',
  'Facebook',
  'WhatsApp',
  'Website',
  'YouTube',
  'X',
  'LinkedIn',
  'Telegram',
  'Threads',
  'Other',
];

// ─── Social media list screen ─────────────────────────────────────────────────

class AdminSocialMediaScreen extends StatelessWidget {
  const AdminSocialMediaScreen({super.key, this.onAddLink});
  final VoidCallback? onAddLink;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SocialLinkStore.instance,
      builder: (context, _) {
        final links = SocialLinkStore.instance.links;
        return Scaffold(
          backgroundColor: DesignTokens.background,
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const ScreenHeader(
                  title: 'Social media',
                  fallbackLocation: '/admin/settings',
                ),
                const SizedBox(height: 20),
                const _StudioContactCard(),
                const SizedBox(height: 20),
                for (final link in links) ...[
                  _SocialLinkCard(link: link),
                  const SizedBox(height: 12),
                ],
                // ── Add another link ──────────────────────────────────────
                GestureDetector(
                  onTap: onAddLink ?? () => _openAddLink(context),
                  child: Container(
                    height: 56,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: const Color(0xFF555555),
                        style: BorderStyle.solid,
                        width: 1.5,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add,
                          color: DesignTokens.studioYellow,
                          size: 20,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Add another link',
                          style: TextStyle(
                            color: DesignTokens.studioYellow,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                // ── Save social media ─────────────────────────────────────
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: DesignTokens.studioYellow,
                      foregroundColor: DesignTokens.cardText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Social media links saved!'),
                        ),
                      );
                    },
                    child: const Text(
                      'Save social media',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static Future<void> _openAddLink(BuildContext context) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const AdminAddSocialLinkScreen(),
      ),
    );
  }
}

class _StudioContactCard extends StatefulWidget {
  const _StudioContactCard();

  @override
  State<_StudioContactCard> createState() => _StudioContactCardState();
}

class _StudioContactCardState extends State<_StudioContactCard> {
  final _formKey = GlobalKey<FormState>();
  late final _phoneCtrl = TextEditingController(
    text: studioRepository.studioContact.phone,
  );
  late final _whatsappCtrl = TextEditingController(
    text: studioRepository.studioContact.whatsapp,
  );
  late final _emailCtrl = TextEditingController(
    text: studioRepository.studioContact.email,
  );

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _whatsappCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  void _saveContact() {
    if (!_formKey.currentState!.validate()) return;
    final phone = StudioValidators.normalizeMalaysianPhone(_phoneCtrl.text);
    final whatsapp = StudioValidators.normalizeMalaysianPhone(
      _whatsappCtrl.text,
    );
    studioRepository.updateStudioContact(
      studioRepository.studioContact.copyWith(
        phone: phone,
        whatsapp: whatsapp,
        email: _emailCtrl.text.trim(),
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Studio contact details saved.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Studio contact (shown in Contact studio)',
              style: TextStyle(
                color: DesignTokens.cardText,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phoneCtrl,
              style: const TextStyle(color: DesignTokens.cardText),
              decoration: const InputDecoration(
                labelText: 'Phone (+60)',
                filled: true,
                fillColor: Color(0xFFF5F5F5),
              ),
              validator: StudioValidators.validatePhone,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _whatsappCtrl,
              style: const TextStyle(color: DesignTokens.cardText),
              decoration: const InputDecoration(
                labelText: 'WhatsApp (+60)',
                filled: true,
                fillColor: Color(0xFFF5F5F5),
              ),
              validator: StudioValidators.validatePhone,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _emailCtrl,
              style: const TextStyle(color: DesignTokens.cardText),
              decoration: const InputDecoration(
                labelText: 'Email',
                filled: true,
                fillColor: Color(0xFFF5F5F5),
              ),
              validator: StudioValidators.validateEmail,
            ),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: DesignTokens.studioYellow,
                foregroundColor: DesignTokens.cardText,
              ),
              onPressed: _saveContact,
              child: const Text(
                'Update studio contact',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Individual link card ─────────────────────────────────────────────────────

class _SocialLinkCard extends StatefulWidget {
  const _SocialLinkCard({required this.link});
  final SocialLink link;

  @override
  State<_SocialLinkCard> createState() => _SocialLinkCardState();
}

class _SocialLinkCardState extends State<_SocialLinkCard> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.link.handle);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          // ── header row ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: DesignTokens.cardText,
                        child: Text(
                          link.initial,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          link.app,
                          style: const TextStyle(
                            color: DesignTokens.cardText,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Flexible(
                        child: Text(
                          'Show on public profile',
                          style: TextStyle(
                            color: Color(0xFF858585),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch(
                        value: link.isPublic,
                        activeThumbColor: DesignTokens.studioYellow,
                        onChanged: (v) =>
                            SocialLinkStore.instance.update(link.id, isPublic: v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // ── handle field ───────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: TextField(
              controller: _ctrl,
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0xFFF5F5F5),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
              style: const TextStyle(
                color: DesignTokens.cardText,
                fontSize: 14,
              ),
              onChanged: (v) =>
                  SocialLinkStore.instance.update(link.id, handle: v),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Add link screen ──────────────────────────────────────────────────────────

class AdminAddSocialLinkScreen extends StatefulWidget {
  const AdminAddSocialLinkScreen({super.key});

  @override
  State<AdminAddSocialLinkScreen> createState() =>
      _AdminAddSocialLinkScreenState();
}

class _AdminAddSocialLinkScreenState extends State<AdminAddSocialLinkScreen> {
  String _selectedApp = 'YouTube';
  final _nameCtrl = TextEditingController(text: 'YouTube');
  final _handleCtrl = TextEditingController();
  bool _isPublic = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _handleCtrl.dispose();
    super.dispose();
  }

  void _selectApp(String app) {
    setState(() {
      _selectedApp = app;
      _nameCtrl.text = app == 'Other' ? '' : app;
    });
  }

  void _addLink() {
    final handle = _handleCtrl.text.trim();
    if (handle.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a link or handle.')),
      );
      return;
    }
    final link = SocialLink(
      id: 'sl${DateTime.now().millisecondsSinceEpoch}',
      app: _selectedApp == 'Other'
          ? (_nameCtrl.text.trim().isEmpty ? 'Other' : _nameCtrl.text.trim())
          : _selectedApp,
      handle: handle,
      isPublic: _isPublic,
    );
    SocialLinkStore.instance.add(link);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const ScreenHeader(
              title: 'Social media',
              fallbackLocation: '/admin/social-media',
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Add another link',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Quick pick',
                    style: TextStyle(color: Color(0xFF858585), fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickApps.map((app) {
                      final sel = _selectedApp == app;
                      return GestureDetector(
                        onTap: () => _selectApp(app),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: sel
                                ? DesignTokens.studioYellow
                                : const Color(0xFFF0F0F0),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            app,
                            style: TextStyle(
                              color: sel
                                  ? DesignTokens.cardText
                                  : const Color(0xFF555555),
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Link name',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: const Color(0xFFF5F5F5),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    style: const TextStyle(color: DesignTokens.cardText),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Link or handle',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _handleCtrl,
                    decoration: InputDecoration(
                      hintText: 'youtube.com/@yourbusiness',
                      hintStyle: const TextStyle(color: Color(0xFF999999)),
                      filled: true,
                      fillColor: const Color(0xFFF5F5F5),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    style: const TextStyle(color: DesignTokens.cardText),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Paste the full link or just your handle.',
                    style: TextStyle(color: Color(0xFF999999), fontSize: 12),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const [
                            Text(
                              'Show on public profile',
                              style: TextStyle(
                                color: DesignTokens.cardText,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Switch off to save it without showing it.',
                              style: TextStyle(
                                color: Color(0xFF858585),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _isPublic,
                        activeThumbColor: DesignTokens.studioYellow,
                        onChanged: (v) => setState(() => _isPublic = v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: DesignTokens.studioYellow,
                  foregroundColor: DesignTokens.cardText,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _addLink,
                child: const Text(
                  'Add link',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: DesignTokens.cardText,
                  side: const BorderSide(color: Color(0xFFCCCCCC)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
