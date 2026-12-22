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
    final deposit = StudioRules.paymentBreakdown(
      basePrice: p.price,
      offerPrice: offerPrice,
      hasPromo: hasPromo,
    ).dueNow;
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
        label: 'Total',
        value: moneyWithCents(effectiveTotal),
        buttonLabel: 'Continue to payment',
        onPressed: _continue,
      ),
      children: [
        WhiteCard(
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: const Color(0xFF4A4640),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.photo_camera_outlined,
                      color: Colors.white38,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.customerTitle,
                          style: const TextStyle(
                            color: DesignTokens.cardText,
                            fontWeight: FontWeight.w900,
                            fontSize: 24,
                          ),
                        ),
                        Text(
                          '${formatHours(p.durationHours)} hours$extra',
                          style: const TextStyle(color: mutedText),
                        ),
                        if (widget.style != null)
                          Text(
                            widget.style!,
                            style: const TextStyle(color: mutedText),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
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
              const Text(
                'Price breakdown',
                style: TextStyle(
                  color: DesignTokens.cardText,
                  fontWeight: FontWeight.w900,
                  fontSize: 24,
                ),
              ),
              const SizedBox(height: 6),
              KeyValueRow(
                label: p.customerTitle,
                value: moneyWithCents(p.price),
              ),
              if (hasPromo)
                KeyValueRow(
                  label: 'Promo (${activeOffer.name})',
                  value: '-${moneyWithCents(p.price - effectiveTotal)}',
                ),
              const Divider(height: 20, color: Color(0xFFE0E0E0)),
              Text(
                hasPromo ? 'Promo bookings are paid in full when you book.' : 'Deposit is due 7 days before your shoot to hold your slot.',
                style: const TextStyle(color: mutedText, fontSize: 13),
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
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          minLines: 2,
          maxLines: 4,
          style: const TextStyle(color: Colors.white, fontSize: 17),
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
