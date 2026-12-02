import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';

import 'customer_widgets.dart';
import 'models/my_booking.dart';
import '../../core/auth/customer_session.dart';
import '../../core/domain/validators.dart';
import '../../core/router/app_router.dart';
import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import '../admin/admin_social_media_screen.dart';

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
  String _profileValue(String? value, String fallback) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? fallback : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: CustomerSession.instance,
          builder: (context, _) {
            final session = CustomerSession.instance;
            final profile = session.isAuthenticated
                ? session.currentUser
                : null;
            final name = _profileValue(profile?.name, widget.name);
            final email = _profileValue(profile?.email, widget.email);
            final phone = _profileValue(profile?.phone, widget.phone);

            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 30),
              children: [
                const ScreenHeader(
                  title: 'Profile',
                  fallbackLocation: '/customer/home',
                ),
                const SizedBox(height: 20),
                if (!session.isAuthenticated)
                  Card(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.lock_outline,
                            size: 36,
                            color: DesignTokens.cardText,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Sign in to view your profile',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: DesignTokens.cardText,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Please sign in or sign up first to access your customer profile.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: const Color(0xFF858585),
                            ),
                            textAlign: TextAlign.center,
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
                        ),
                      ),
                    ],
                  ),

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
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 22),
                  _ProfileContactCard(phone: phone, email: email),
                  const SizedBox(height: 28),
                  Text(
                    'Upcoming shoots',
                    style: theme.textTheme.titleLarge?.copyWith(fontSize: 28),
                  ),
                  const SizedBox(height: 12),
                  _UpcomingShoots(signedIn: widget.signedIn),
                  const SizedBox(height: 28),
                  Text(
                    'Booking history',
                    style: theme.textTheme.titleLarge?.copyWith(fontSize: 28),
                  ),
                  const SizedBox(height: 12),
                  const _BookingHistory(),
                  const SizedBox(height: 28),
                  Text(
                    'Settings',
                    style: theme.textTheme.titleLarge?.copyWith(fontSize: 28),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    color: const Color.fromARGB(255, 255, 255, 255),
                    child: Column(
                      children: [
                        _ProfileSettingRow(
                          icon: Icons.person_outline,
                          label: 'Personal details',
                          onTap: _editProfile,
                        ),
                        _ProfileSettingRow(
                          icon: Icons.favorite_border,
                          label: 'Saved',
                          onTap: () => _showMessage('Saved photoshoots'),
                        ),
                      ],
                    ),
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
                          ),
                        ),
                        _SocialLinkRow(
                          label: 'Instagram',
                          icon: Icons.camera_alt_outlined,
                          onTap: () => _openSocialLink(
                            Uri.parse(
                              'https://www.instagram.com/blackboxstudioo?gwpx=MTFrcXVtejE4NmJkag==',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  void _showMessage(String label) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$label is coming soon.')));
  }

  void _editProfile() {
    final session = CustomerSession.instance;
    if (!session.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please sign in or sign up to view personal details.'),
        ),
      );
      return;
    }

    final profile = session.currentUser;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(DesignTokens.cardRadius),
        ),
      ),
      builder: (context) => EditProfileSheet(
        name: _profileValue(profile?.name, widget.name),
        email: _profileValue(profile?.email, widget.email),
        phone: _profileValue(profile?.phone, widget.phone),
      ),
    );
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
      listenable: studioRepository,
      builder: (context, _) {
        final items = signedIn
            ? studioRepository.customerBookings.upcoming
            : const <MyBooking>[];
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

class _BookingHistory extends StatelessWidget {
  const _BookingHistory();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) {
        final now = DateTime.now();
        final bookings = studioRepository.customerBookings.historyAt(now);

        if (bookings.isEmpty) {
          return const Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No past bookings yet.',
                style: TextStyle(color: mutedText),
              ),
            ),
          );
        }

        return Column(
          children: [
            for (final booking in bookings)
              _BookingHistoryCard(booking: booking, now: now),
          ],
        );
      },
    );
  }
}

class _BookingHistoryCard extends StatelessWidget {
  const _BookingHistoryCard({required this.booking, required this.now});

  final MyBooking booking;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final adminBooking = studioRepository.customerBookings.paymentsOf(
      booking.ref,
    );
    final status = adminBooking == null
        ? CustomerStatus.paymentDue
        : customerStatus(adminBooking);
    final isCompleted =
        booking.when.isBefore(now) && status == CustomerStatus.confirmed;
    final packageName = adminBooking?.packageName ?? 'Photo session';

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
        onTap: () => context.go('/customer/bookings/${booking.ref}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              DateBadge(date: booking.when),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      packageName,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: DesignTokens.cardText,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${dayLabel(booking.when)} ${booking.when.year} · '
                      '${timeLabel(booking.when)}',
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: const Color(0xFF858585)),
                    ),
                    Text(
                      booking.location,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: const Color(0xFF858585)),
                    ),
                    const SizedBox(height: 8),
                    if (isCompleted)
                      const _CompletedStatusPill()
                    else
                      CustomerStatusPill(status: status),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: mutedText),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompletedStatusPill extends StatelessWidget {
  const _CompletedStatusPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: DesignTokens.confirmedGreen,
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'Completed',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
    );
  }
}

class _UpcomingShootCard extends StatelessWidget {
  const _UpcomingShootCard({required this.booking});

  final MyBooking booking;

  @override
  Widget build(BuildContext context) {
    final payments = studioRepository.customerBookings.paymentsOf(booking.ref);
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
