import 'package:intl/intl.dart';

final _inrWhole = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

final _inrDecimal = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);

/// Formats a numeric amount in Indian Rupee format (e.g. ₹1,25,000).
String formatInr(num amount, {bool forceDecimals = false}) {
  if (!forceDecimals && amount == amount.roundToDouble()) {
    return _inrWhole.format(amount);
  }
  return _inrDecimal.format(amount);
}

/// Converts a rupee amount into Indian numbering words
/// (e.g. 125000 -> "Rupees One Lakh Twenty Five Thousand Only").
String amountToIndianWords(num amount) {
  if (amount <= 0) return 'Rupees Zero Only';
  final rupees = amount.floor();
  final paise = ((amount - rupees) * 100).round();

  final rupeeWords = _convertIntToIndianWords(rupees);
  if (paise > 0) {
    final paiseWords = _convertIntToIndianWords(paise);
    return 'Rupees $rupeeWords and Paise $paiseWords Only';
  }
  return 'Rupees $rupeeWords Only';
}

const _ones = [
  '',
  'One',
  'Two',
  'Three',
  'Four',
  'Five',
  'Six',
  'Seven',
  'Eight',
  'Nine',
  'Ten',
  'Eleven',
  'Twelve',
  'Thirteen',
  'Fourteen',
  'Fifteen',
  'Sixteen',
  'Seventeen',
  'Eighteen',
  'Nineteen',
];

const _tens = [
  '',
  '',
  'Twenty',
  'Thirty',
  'Forty',
  'Fifty',
  'Sixty',
  'Seventy',
  'Eighty',
  'Ninety',
];

String _twoDigits(int n) {
  if (n == 0) return '';
  if (n < 20) return _ones[n];
  final t = _tens[n ~/ 10];
  final o = _ones[n % 10];
  return o.isEmpty ? t : '$t $o';
}

String _threeDigits(int n) {
  if (n == 0) return '';
  final h = n ~/ 100;
  final rem = n % 100;
  final parts = <String>[
    if (h > 0) '${_ones[h]} Hundred',
    if (rem > 0) _twoDigits(rem),
  ];
  return parts.join(' ');
}

String _convertIntToIndianWords(int n) {
  if (n == 0) return 'Zero';
  final parts = <String>[];

  final crore = n ~/ 10000000;
  var rem = n % 10000000;
  if (crore > 0) parts.add('${_convertIntToIndianWords(crore)} Crore');

  final lakh = rem ~/ 100000;
  rem = rem % 100000;
  if (lakh > 0) parts.add('${_twoDigits(lakh)} Lakh');

  final thousand = rem ~/ 1000;
  rem = rem % 1000;
  if (thousand > 0) parts.add('${_twoDigits(thousand)} Thousand');

  if (rem > 0) parts.add(_threeDigits(rem));

  return parts.join(' ');
}
