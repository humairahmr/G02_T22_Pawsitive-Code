import 'package:flutter/material.dart';

import '../../theme/design_tokens.dart';
import 'customer_widgets.dart';

enum LegalSection { terms, privacy, studioPolicy }

class CustomerLegalScreen extends StatelessWidget {
  const CustomerLegalScreen({super.key, required this.section});

  final LegalSection section;

  String get _title => switch (section) {
    LegalSection.terms => 'Terms of Service',
    LegalSection.privacy => 'Privacy Notice',
    LegalSection.studioPolicy => 'Studio Policy',
  };

  @override
  Widget build(BuildContext context) {
    return CustomerPage(
      title: _title,
      fallbackLocation: '/customer/profile',
      children: [
        WhiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: switch (section) {
              LegalSection.studioPolicy => const [
                _PolicyBlock(
                  heading: 'Deposit rule',
                  body:
                      'Standard bookings require a 50% deposit due 7 days before your shoot date to hold your slot.',
                ),
                _PolicyBlock(
                  heading: 'Promos & offers',
                  body:
                      'When a promo or offer is applied, the full offer amount is paid immediately at booking.',
                ),
                _PolicyBlock(
                  heading: 'Cancellation & rescheduling',
                  body:
                      '[PLACEHOLDER: Insert your studio cancellation window, deposit refund/transfer terms, and rescheduling notice period here.]',
                ),
              ],
              LegalSection.privacy => const [
                _PolicyBlock(
                  heading: 'What we collect',
                  body:
                      'We only collect your name, phone number, email, and booking preferences needed to schedule and coordinate your shoot.',
                ),
                _PolicyBlock(
                  heading: 'Optional maternity due date',
                  body:
                      'If you choose a Maternity session, your due date is completely optional and only used to suggest weeks 28–34.',
                ),
                _PolicyBlock(
                  heading: 'Data handling',
                  body:
                      '[PLACEHOLDER: Insert your studio data retention and contact details for privacy requests here.]',
                ),
              ],
              LegalSection.terms => const [
                _PolicyBlock(
                  heading: 'Booking confirmation',
                  body:
                      'Slots are confirmed once the studio verifies your deposit or full promo payment receipt.',
                ),
                _PolicyBlock(
                  heading: 'General terms',
                  body:
                      '[PLACEHOLDER: Insert your studio terms of service, photo delivery timeline, and usage rights here.]',
                ),
              ],
            },
          ),
        ),
      ],
    );
  }
}

class _PolicyBlock extends StatelessWidget {
  const _PolicyBlock({required this.heading, required this.body});

  final String heading;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: const TextStyle(
              color: DesignTokens.cardText,
              fontWeight: FontWeight.bold,
              fontSize: 17,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: const TextStyle(
              color: DesignTokens.cardText,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
