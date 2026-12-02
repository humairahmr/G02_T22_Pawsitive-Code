import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';

import 'customer_widgets.dart';
import 'models/my_booking.dart';
<<<<<<< HEAD
=======
import '../../core/auth/customer_session.dart';
import '../../core/domain/validators.dart';
import '../../core/router/app_router.dart';
import '../../core/state/studio_repository.dart';
>>>>>>> 3a371fa (connect both the function of admin to customer)
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';

class CustomerProfileScreen extends StatefulWidget {
  const CustomerProfileScreen({
    super.key,
    this.name = 'Dayang',
    this.email = 'xxxx@gmail.com',
    this.phone = '+60 xx-xxxxxxx',
    this.signedIn = true,
  });

  final String name;
  final String email;
  final String phone;
  final bool signedIn;

  @override
  State<CustomerProfileScreen> createState() => _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends State<CustomerProfileScreen> {
  bool _bookingReminderEnabled = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 30),
              children: [
                const ScreenHeader(
                  title: 'Profile',
                  fallbackLocation: '/customer/home',
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 42,
                      backgroundColor: DesignTokens.studioYellow,
                      foregroundColor: DesignTokens.cardText,
                      child: Text(
                        widget.name.isEmpty
                            ? 'D'
                            : widget.name[0].toUpperCase(),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: DesignTokens.cardText,
                          fontSize: 38,
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.name,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            widget.email,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: DesignTokens.studioYellow,
                              foregroundColor: DesignTokens.cardText,
                            ),
                            onPressed: () => context.go(
                              '/customer/login?from=/customer/profile',
                            ),
                            child: const Text('Sign in'),
                          ),
                        ],
                      ),
                    ),
<<<<<<< HEAD
                  ],
                ),
                const SizedBox(height: 22),
                _ProfileContactCard(phone: widget.phone, email: widget.email),
                const SizedBox(height: 28),
                Text(
                  'Upcoming shoots',
                  style: theme.textTheme.titleLarge?.copyWith(fontSize: 28),
                ),
                const SizedBox(height: 12),
                _UpcomingShoots(signedIn: widget.signedIn),
                const SizedBox(height: 28),
                Text(
                  'Settings',
                  style: theme.textTheme.titleLarge?.copyWith(fontSize: 28),
                ),
                const SizedBox(height: 12),
                Card(
                  color: Colors.white,
                  child: Column(
                    children: [
                      _ProfileSettingRow(
                        icon: Icons.person_outline,
                        label: 'Personal details',
                        onTap: () => _showMessage('Personal details'),
                      ),
                      _ProfileSettingRow(
                        icon: Icons.favorite_border,
                        label: 'Saved',
                        onTap: () => _showMessage('Saved photoshoots'),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.notifications_none,
                              color: DesignTokens.cardText,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Booking reminder',
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: DesignTokens.cardText,
                                ),
                              ),
                            ),
                            MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Switch.adaptive(
                                value: _bookingReminderEnabled,
                                activeTrackColor: DesignTokens.studioYellow,
                                activeThumbColor: DesignTokens.cardText,
                                onChanged: (value) {
                                  setState(() {
                                    _bookingReminderEnabled = value;
                                  });
                                },
                              ),
                            ),
                          ],
=======
                  )
                else ...[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 42,
                            backgroundColor: DesignTokens.studioYellow,
                            foregroundColor: DesignTokens.cardText,
                            child: Text(
                              name.isEmpty ? 'D' : name[0].toUpperCase(),
                              style: theme.textTheme.headlineMedium?.copyWith(
                                color: DesignTokens.cardText,
                                fontSize: 38,
                              ),
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        color: DesignTokens.cardText,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  email,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: const Color(0xFF858585),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: customerRed,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () {
                            studioRepository.signOutAll();
                            authState.signOut();
                            context.go('/');
                          },
                          icon: const Icon(Icons.logout),
                          label: const Text(
                            'Log out',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
>>>>>>> 3a371fa (connect both the function of admin to customer)
                        ),
                      ),
                    ],
                  ),
<<<<<<< HEAD
                ),
                const SizedBox(height: 28),
                Text(
                  'Stay connected',
                  style: theme.textTheme.titleLarge?.copyWith(fontSize: 28),
                ),
                const SizedBox(height: 12),
                Card(
                  color: Colors.white,
                  child: Column(
                    children: [
                      _SocialLinkRow(
                        label: 'Facebook',
                        icon: Icons.facebook,
                        onTap: () => _openSocialLink(
                          Uri.parse('https://www.facebook.com/'),
=======

                  const SizedBox(height: 28),
                  Text(
                    'Stay connected',
                    style: theme.textTheme.titleLarge?.copyWith(fontSize: 28),
                  ),
                  const SizedBox(height: 12),
                  ListenableBuilder(
                    listenable: SocialLinkStore.instance,
                    builder: (context, _) {
                      final publicLinks = SocialLinkStore.instance.publicLinks;
                      if (publicLinks.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Card(
                        color: Colors.white,
                        child: Column(
                          children: publicLinks.map((link) {
                            return _SocialLinkRow(
                              label: link.app,
                              icon: _iconForApp(link.app),
                              onTap: () => _openSocialLink(Uri.parse(link.url)),
                            );
                          }).toList(),
>>>>>>> 3a371fa (connect both the function of admin to customer)
                        ),
                      ),
                      _SocialLinkRow(
                        label: 'Instagram',
                        icon: Icons.camera_alt_outlined,
                        onTap: () => _openSocialLink(
                          Uri.parse('https://www.instagram.com/'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showMessage(String label) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$label is coming soon.')));
  }

  Future<void> _openSocialLink(Uri uri) async {
    final didLaunch = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!didLaunch && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this social link.')),
      );
    }
  }
<<<<<<< HEAD
=======

  IconData _iconForApp(String app) {
    return switch (app) {
      'Instagram' => Icons.camera_alt_outlined,
      'Facebook' => Icons.facebook,
      'WhatsApp' => Icons.chat_outlined,
      'YouTube' => Icons.play_circle_outline,
      'Website' => Icons.language,
      _ => Icons.link,
    };
  }
}

class EditProfileSheet extends StatefulWidget {
  const EditProfileSheet({
    super.key,
    required this.name,
    required this.email,
    required this.phone,
  });

  final String name;
  final String email;
  final String phone;

  @override
  State<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<EditProfileSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.name);
  late final _phoneController = TextEditingController(text: widget.phone);
  late final _emailController = TextEditingController(text: widget.email);
  bool _isSaving = false;
  String? _saveError;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    try {
      final normalizedPhone = StudioValidators.normalizeMalaysianPhone(
        _phoneController.text,
      );
      CustomerSession.instance.updateProfile(
        name: _nameController.text.trim(),
        phone: normalizedPhone,
        email: _emailController.text.trim(),
      );
      await studioRepository.flush();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile saved successfully.')),
      );
      Navigator.of(context).pop();
    } on StudioPersistenceException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _saveError = 'Could not save your profile: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 24, 24, bottomInset + 24),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit Profile',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: DesignTokens.cardText,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: _nameController,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: Colors.black),
                  cursorColor: Colors.black,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    labelStyle: TextStyle(color: Colors.black54),
                    floatingLabelStyle: TextStyle(color: Colors.black),
                  ),
                  validator: StudioValidators.validateName,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: Colors.black),
                  cursorColor: Colors.black,
                  decoration: const InputDecoration(
                    labelText: 'Phone (+60)',
                    labelStyle: TextStyle(color: Colors.black54),
                    floatingLabelStyle: TextStyle(color: Colors.black),
                  ),
                  validator: StudioValidators.validatePhone,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: Colors.black),
                  cursorColor: Colors.black,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    labelStyle: TextStyle(color: Colors.black54),
                    floatingLabelStyle: TextStyle(color: Colors.black),
                  ),
                  validator: StudioValidators.validateEmail,
                ),
                const SizedBox(height: 20),
                if (_saveError != null) ...[
                  Text(
                    _saveError!,
                    style: TextStyle(
                      color: customerRed,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                FilledButton(
                  onPressed: _isSaving ? null : _save,
                  child: _isSaving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
>>>>>>> 3a371fa (connect both the function of admin to customer)
}

class _ProfileContactCard extends StatelessWidget {
  const _ProfileContactCard({required this.phone, required this.email});

  final String phone;
  final String email;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          children: [
            _ContactLine(label: 'Phone', value: phone),
            _ContactLine(label: 'Email', value: email),
          ],
        ),
      ),
    );
  }
}

class _ContactLine extends StatelessWidget {
  const _ContactLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: const Color(0xFF858585)),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: DesignTokens.cardText,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpcomingShoots extends StatelessWidget {
  const _UpcomingShoots({required this.signedIn});

  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: myBookingStore,
      builder: (context, _) {
        final items = signedIn ? myBookingStore.upcoming : const <MyBooking>[];
        if (items.isEmpty) {
          return const Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No upcoming shoots yet.',
                style: TextStyle(color: mutedText),
              ),
            ),
          );
        }
        return Column(
          children: [
            for (final booking in items) _UpcomingShootCard(booking: booking),
          ],
        );
      },
    );
  }
}

class _UpcomingShootCard extends StatelessWidget {
  const _UpcomingShootCard({required this.booking});

  final MyBooking booking;

  @override
  Widget build(BuildContext context) {
    final payments = myBookingStore.paymentsOf(booking.ref);
    final title = payments?.packageName ?? 'Photo session';
    final status = payments == null
        ? CustomerStatus.paymentDue
        : customerStatus(payments);

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                DateBadge(date: booking.when),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: DesignTokens.cardText,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${weekdayShort(booking.when)} · '
                        '${timeLabel(booking.when)} · ${booking.location}',
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: const Color(0xFF858585)),
                      ),
                      const SizedBox(height: 8),
                      CustomerStatusPill(status: status),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1, color: Color(0xFFB7B0A9)),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () =>
                    context.go('/customer/bookings/${booking.ref}'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF858585),
                ),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right),
                label: const Text('See details'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSettingRow extends StatelessWidget {
  const _ProfileSettingRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: DesignTokens.cardText),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(color: DesignTokens.cardText),
              ),
            ),
            const Icon(
              Icons.chevron_right,
              color: DesignTokens.cardText,
              size: 28,
            ),
          ],
        ),
      ),
    );
  }
}

class _SocialLinkRow extends StatelessWidget {
  const _SocialLinkRow({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 28, color: DesignTokens.cardText),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: DesignTokens.cardText,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const Icon(
              Icons.open_in_new,
              color: DesignTokens.cardText,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}
