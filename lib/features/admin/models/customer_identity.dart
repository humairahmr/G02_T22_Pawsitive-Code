import 'admin_booking.dart';

/// A legacy booking without a UID cannot establish ownership of other bookings.
class CustomerIdentity {
  const CustomerIdentity({this.uid, this.ref});

  final String? uid;
  final String? ref;

  bool get hasAccount => uid?.trim().isNotEmpty == true;

  bool matches(AdminBooking booking) {
    if (hasAccount) return booking.customerUid == uid;
    return ref?.isNotEmpty == true &&
        booking.ref == ref &&
        (booking.customerUid?.trim().isEmpty ?? true);
  }

  String get location => hasAccount
      ? '/admin/customers/${Uri.encodeComponent(uid!)}'
      : '/admin/customers/booking/${Uri.encodeComponent(ref!)}';
}
