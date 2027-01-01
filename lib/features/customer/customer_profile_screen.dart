import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';

import 'customer_widgets.dart';
import 'account_deletion.dart';
import 'models/my_booking.dart';
import '../../core/auth/customer_session.dart';
import '../../core/domain/validators.dart';
import '../../core/router/app_router.dart';
import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import '../admin/admin_social_media_screen.dart';
import '../admin/models/admin_booking.dart';
import 'shoot.dart';

class CustomerProfileScreen extends StatefulWidget {
  const CustomerProfileScreen({
    super.key,
    this.name = 'Dayang',
    this.email = 'xxxx@gmail.com',
    this.phone = '+60 xx-xxxxxxx',
    this.signedIn = true,
    this.firestore,
  });

  final String name;
  final String email;
  final String phone;
  final bool signedIn;
  final FirebaseFirestore? firestore;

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
                              style: theme.textTheme.displayLarge?.copyWith(
                                color: DesignTokens.cardText,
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
                                        color: Colors.white,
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
                  const SizedBox(height: 22),
                  _ProfileContactCard(phone: phone, email: email),
                  const SizedBox(height: 28),
                  Text('Upcoming shoots', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 12),
                  _UpcomingShoots(signedIn: widget.signedIn),
                  const SizedBox(height: 28),
                  Text('Booking history', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 12),
                  _BookingHistory(firestore: widget.firestore),
                  const SizedBox(height: 28),
                  Text('Settings', style: theme.textTheme.titleLarge),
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
                          onTap: () => context.push('/customer/saved'),
                        ),
                        if (widget.signedIn)
                          _ProfileSettingRow(
                            icon: Icons.person_remove_outlined,
                            label: 'Delete account',
                            onTap: () => openAccountDeletion(context),
                          ),
                      ],
                    ),
                  ),
                  ListenableBuilder(
                    listenable: SocialLinkStore.instance,
                    builder: (context, _) {
                      final publicLinks = SocialLinkStore.instance.publicLinks;
                      if (publicLinks.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 28),
                          Text(
                            'Stay connected',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          Card(
                            color: Colors.white,
                            child: Column(
                              children: publicLinks.map((link) {
                                return _SocialLinkRow(
                                  label: link.app,
                                  icon: _iconForApp(link.app),
                                  onTap: () =>
                                      _openSocialLink(Uri.parse(link.url)),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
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

const _fullMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _fullDateLabel(DateTime dt) =>
    '${dt.day} ${_fullMonths[dt.month - 1]} ${dt.year}';

bool _isHistoryBooking(MyBooking booking, DateTime now) {
  final admin = studioRepository.customerBookings.paymentsOf(booking.ref);
  if (admin != null &&
      (admin.isCompleted ||
          customerStatus(admin) == CustomerStatus.cancelled)) {
    return true;
  }
  return !booking.when.isAfter(now);
}

bool _canWriteReview(MyBooking booking, AdminBooking? admin, DateTime now) =>
    admin != null &&
    admin.isCompleted &&
    admin.isConfirmed &&
    !booking.when.isAfter(now);

class _UpcomingShoots extends StatelessWidget {
  const _UpcomingShoots({required this.signedIn});

  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) {
        final now = DateTime.now();
        final items = signedIn
            ? studioRepository.customerBookings.upcoming
                  .where((booking) => !_isHistoryBooking(booking, now))
                  .toList()
            : const <MyBooking>[];
        if (items.isEmpty) {
          return const Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No upcoming shoots yet.',
                style: TextStyle(color: Color(0xFF595959)),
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
  const _BookingHistory({this.firestore});

  final FirebaseFirestore? firestore;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) {
        final now = DateTime.now();
        final store = studioRepository.customerBookings;
        final seen = <String>{};
        final bookings = <MyBooking>[
          for (final booking in [...store.historyAt(now), ...store.upcoming])
            if (_isHistoryBooking(booking, now) && seen.add(booking.ref))
              booking,
        ]..sort((a, b) => b.when.compareTo(a.when));

        if (bookings.isEmpty) {
          return const Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No past bookings yet.',
                style: TextStyle(color: Color(0xFF595959)),
              ),
            ),
          );
        }

        return Column(
          children: [
            for (final booking in bookings)
              _BookingHistoryCard(
                key: ValueKey(booking.ref),
                booking: booking,
                firestore: firestore,
              ),
          ],
        );
      },
    );
  }
}

class _BookingHistoryCard extends StatelessWidget {
  const _BookingHistoryCard({super.key, required this.booking, this.firestore});

  final MyBooking booking;
  final FirebaseFirestore? firestore;

  @override
  Widget build(BuildContext context) {
    final adminBooking = studioRepository.customerBookings.paymentsOf(
      booking.ref,
    );
    final packageName = customerPackageTitle(
      adminBooking?.packageName ?? 'Photo session',
    );
    final now = DateTime.now();

    if (_canWriteReview(booking, adminBooking, now)) {
      return _CompletedReviewHistoryCard(
        booking: booking,
        packageName: packageName,
        firestore: firestore,
      );
    }

    final status = adminBooking == null
        ? CustomerStatus.paymentDue
        : customerStatus(adminBooking);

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
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: DesignTokens.cardText),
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
                    CustomerStatusPill(
                      status: status,
                      completed: adminBooking?.isCompleted == true,
                    ),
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

class _CompletedReviewHistoryCard extends StatefulWidget {
  const _CompletedReviewHistoryCard({
    required this.booking,
    required this.packageName,
    this.firestore,
  });

  final MyBooking booking;
  final String packageName;
  final FirebaseFirestore? firestore;

  @override
  State<_CompletedReviewHistoryCard> createState() =>
      _CompletedReviewHistoryCardState();
}

class _CompletedReviewHistoryCardState
    extends State<_CompletedReviewHistoryCard> {
  FirebaseFirestore? get _db =>
      widget.firestore ??
      (Firebase.apps.isEmpty ? null : FirebaseFirestore.instance);

  late var _reviewStream = _db
      ?.collection('reviews')
      .doc(widget.booking.ref)
      .snapshots();

  @override
  void didUpdateWidget(covariant _CompletedReviewHistoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.booking.ref != widget.booking.ref ||
        oldWidget.firestore != widget.firestore) {
      _reviewStream = _db
          ?.collection('reviews')
          .doc(widget.booking.ref)
          .snapshots();
    }
  }

  void _openReview() =>
      context.push('/customer/bookings/${widget.booking.ref}/review');

  @override
  Widget build(BuildContext context) {
    final stream = _reviewStream;
    if (stream == null) {
      return _card(context, reviewData: null);
    }
    return StreamBuilder(
      stream: stream,
      builder: (context, snapshot) {
        final data = !snapshot.hasError && snapshot.data?.exists == true
            ? snapshot.data!.data()
            : null;
        return _card(context, reviewData: data);
      },
    );
  }

  Widget _card(
    BuildContext context, {
    required Map<String, dynamic>? reviewData,
  }) {
    final hasReview = reviewData != null;
    final dateTimeText =
        '${_fullDateLabel(widget.booking.when)} · ${timeLabel(widget.booking.when)}';
    final reviewText = (reviewData?['review'] as String?)?.trim() ?? '';
    final rating = (reviewData?['rating'] as num?)?.round().clamp(0, 5) ?? 0;

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
        onTap: () => context.go('/customer/bookings/${widget.booking.ref}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.packageName,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: DesignTokens.cardText,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hasReview ? dateTimeText : '$dateTimeText · Awaiting review',
                style: const TextStyle(color: Color(0xFF9E9E9E), fontSize: 12),
              ),
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerLeft,
                child: CustomerStatusPill(
                  status: CustomerStatus.confirmed,
                  completed: true,
                ),
              ),
              if (hasReview) ...[
                const SizedBox(height: 8),
                const Text(
                  'Your review',
                  style: TextStyle(color: Color(0xFF9E9E9E), fontSize: 12),
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        reviewText.isEmpty
                            ? 'No comment added.'
                            : '"$reviewText"',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: DesignTokens.cardText,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 1; i <= 5; i++)
                          Icon(
                            Icons.star_rounded,
                            size: 16,
                            color: i <= rating
                                ? DesignTokens.studioYellow
                                : const Color(0xFFBDBDBD),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                height: 40,
                child: hasReview
                    ? OutlinedButton(
                        onPressed: _openReview,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: DesignTokens.cardText,
                          side: const BorderSide(
                            color: DesignTokens.studioYellow,
                            width: 1.5,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        child: const Text(
                          'View your review',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      )
                    : FilledButton(
                        onPressed: _openReview,
                        style: FilledButton.styleFrom(
                          backgroundColor: DesignTokens.studioYellow,
                          foregroundColor: DesignTokens.cardText,
                          shape: const StadiumBorder(),
                        ),
                        child: const Text(
                          'Write review',
                          style: TextStyle(fontWeight: FontWeight.bold),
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

class _UpcomingShootCard extends StatelessWidget {
  const _UpcomingShootCard({required this.booking});

  final MyBooking booking;

  @override
  Widget build(BuildContext context) {
    final payments = studioRepository.customerBookings.paymentsOf(booking.ref);
    final title = customerPackageTitle(
      payments?.packageName ?? 'Photo session',
    );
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
                      CustomerStatusPill(
                        status: status,
                        completed: payments?.isCompleted == true,
                      ),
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
