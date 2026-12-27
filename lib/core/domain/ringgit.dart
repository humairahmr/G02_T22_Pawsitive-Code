/// Convert to integer sen before splitting the whole and fractional parts.
int ringgitToSen(double amount) => (amount * 100).round();

String formatRinggitSen(int sen, {bool alwaysShowSen = false}) {
  final whole = (sen.abs() ~/ 100).toString();
  final cents = sen.abs() % 100;
  final buffer = StringBuffer(sen < 0 ? 'RM -' : 'RM ');

  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buffer.write(',');
    buffer.write(whole[i]);
  }

  if (alwaysShowSen || cents != 0) {
    buffer.write('.${cents.toString().padLeft(2, '0')}');
  }

  return buffer.toString();
}
