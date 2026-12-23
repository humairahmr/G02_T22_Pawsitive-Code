import 'shoot.dart';

import 'package:flutter/material.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/studio_package.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

class CustomerSummaryScreen extends StatefulWidget {
  const CustomerSummaryScreen({
    super.key,
    required this.package,
    required this.when,
    required this.onContinue,
    this.style,
    this.fromPackage = false,
    this.store,
    this.location = 'Miri',
    this.locationLatitude,
    this.locationLongitude,
  });

  final StudioPackage package;
  final DateTime when;
  final String? style; // e.g. "Outdoor · Golden hour"
  final bool fromPackage;
  final MyBookingStore? store;
  final String location;
  final double? locationLatitude;
  final double? locationLongitude;
  final ValueChanged<BookingDraft> onContinue;

  @override
  State<CustomerSummaryScreen> createState() => _CustomerSummaryScreenState();
}

class _CustomerSummaryScreenState extends State<CustomerSummaryScreen> {
  final _note = TextEditingController();

  MyBookingStore get _store =>
      widget.store ?? studioRepository.customerBookings;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _continue() {
    final pkg =
        studioRepository.packages.byId(widget.package.id) ?? widget.package;
    final activeOffer = studioRepository.activeOfferForPackage(pkg.id);
    final offerPrice = activeOffer?.applyToPrice(pkg.price);
    widget.onContinue(
      BookingDraft(
        ref: _store.nextRef(widget.when),
        package: pkg,
        when: widget.when,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        style: widget.style,
        location: widget.location,
        locationLatitude: widget.locationLatitude,
        locationLongitude: widget.locationLongitude,
        fromPackage: widget.fromPackage,
        offerPrice: offerPrice,
        offerId: activeOffer?.id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) => _buildSummary(
        context,
        studioRepository.packages.byId(widget.package.id) ?? widget.package,
      ),
    );
  }

  Widget _buildSummary(BuildContext context, StudioPackage p) {
    final w = widget.when;
    final activeOffer = studioRepository.activeOfferForPackage(p.id);
    final offerPrice = activeOffer?.applyToPrice(p.price);
    final effectiveTotal = offerPrice ?? p.price;
    final hasPromo = activeOffer != null;
    final breakdown = StudioRules.paymentBreakdown(
      basePrice: p.price,
      offerPrice: offerPrice,
      hasPromo: hasPromo,
    );
    final deposit = breakdown.dueNow;
    final balanceToPay = effectiveTotal - deposit;
    final extra = p.included.length > 1 ? ' · ${p.included[1]}' : '';
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      borderSide: BorderSide(color: Colors.white, width: 1.5),
    );

    return CustomerPage(
      title: 'Booking',
      fallbackLocation: '/customer/booking',
      stepper: CheckoutStepper(
        current: 2,
        firstLabel: widget.fromPackage ? 'Details' : 'Booking',
      ),
      bottom: CustomerBottomBar(
        label: hasPromo ? 'Total' : 'Deposit total',
        value: moneyWithCents(deposit),
        buttonLabel: 'Continue to payment',
        onPressed: _continue,
      ),
      children: [
        WhiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.customerTitle,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: DesignTokens.cardText),
              ),
              Text(
                '${formatHours(p.durationHours)} hours$extra',
                style: const TextStyle(color: mutedText),
              ),
              if (widget.style != null)
                Text(widget.style!, style: const TextStyle(color: mutedText)),
              const Divider(height: 24, color: Color(0xFFE0E0E0)),
              KeyValueRow(label: 'Date', value: '${dayLabel(w)} ${w.year}'),
              KeyValueRow(label: 'Time', value: timeLabel(w)),
              KeyValueRow(label: 'Location', value: widget.location),
            ],
          ),
        ),
        const SizedBox(height: 16),
        WhiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Price breakdown',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: DesignTokens.cardText),
              ),
              const SizedBox(height: 6),
              if (hasPromo) ...[
                KeyValueRow(
                  label: p.customerTitle,
                  value: moneyWithCents(p.price),
                ),
                KeyValueRow(
                  label: 'Promo (${activeOffer.name})',
                  value: '-${moneyWithCents(p.price - effectiveTotal)}',
                ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Total', style: TextStyle(color: mutedText)),
                    Text(
                      moneyWithCents(effectiveTotal),
                      style: const TextStyle(color: mutedText),
                    ),
                  ],
                ),
              ),
              if (!hasPromo)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Balance to pay',
                        style: TextStyle(color: mutedText),
                      ),
                      Text(
                        moneyWithCents(balanceToPay),
                        style: const TextStyle(color: mutedText),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 20, color: Color(0xFFE0E0E0)),
              Text(
                hasPromo ? 'Promo bookings are paid in full when you book.' : 'Deposit is due 7 days before your shoot to hold your slot.',
                style: const TextStyle(color: mutedText, fontSize: 12),
              ),
              KeyValueRow(
                label: hasPromo ? 'Paid in full' : 'Deposit',
                value: moneyWithCents(deposit),
                big: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Special requests (optional)',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          minLines: 2,
          maxLines: 4,
          style: const TextStyle(color: Colors.white, fontSize: 16),
          decoration: InputDecoration(
            hintText: 'e.g. 6 family members joining us, please bring a small backdrop',
            hintStyle: const TextStyle(color: Colors.white54),
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide: const BorderSide(
                color: DesignTokens.studioYellow,
                width: 2,
              ),
            ),
            contentPadding: const EdgeInsets.all(18),
          ),
        ),
      ],
    );
  }
}
