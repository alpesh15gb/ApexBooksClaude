/// Converts an amount to Indian-style words, e.g.
/// 125050.5 -> "Rupees One Lakh Twenty Five Thousand Fifty and Fifty Paise Only".
String amountInWords(double amount) {
  final negative = amount < 0;
  final abs = amount.abs();
  var rupees = abs.floor();
  var paise = ((abs - rupees) * 100).round();
  if (paise == 100) {
    rupees += 1;
    paise = 0;
  }
  final buffer = StringBuffer();
  if (negative) buffer.write('Minus ');
  buffer.write('Rupees ');
  buffer.write(rupees == 0 ? 'Zero' : numberToIndianWords(rupees));
  if (paise > 0) {
    buffer.write(' and ${numberToIndianWords(paise)} Paise');
  }
  buffer.write(' Only');
  return buffer.toString();
}

const _ones = [
  '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine',
  'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen',
  'Seventeen', 'Eighteen', 'Nineteen',
];
const _tens = [
  '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty',
  'Ninety',
];

String _twoDigits(int n) {
  if (n < 20) return _ones[n];
  final t = _tens[n ~/ 10];
  final o = _ones[n % 10];
  return o.isEmpty ? t : '$t $o';
}

String _threeDigits(int n) {
  final h = n ~/ 100;
  final rest = n % 100;
  final parts = <String>[];
  if (h > 0) parts.add('${_ones[h]} Hundred');
  if (rest > 0) parts.add(_twoDigits(rest));
  return parts.join(' ');
}

/// Indian numbering system: crore, lakh, thousand, hundred.
String numberToIndianWords(int n) {
  if (n == 0) return 'Zero';
  final parts = <String>[];
  final crore = n ~/ 10000000;
  n %= 10000000;
  final lakh = n ~/ 100000;
  n %= 100000;
  final thousand = n ~/ 1000;
  n %= 1000;
  if (crore > 0) parts.add('${numberToIndianWords(crore)} Crore');
  if (lakh > 0) parts.add('${_twoDigits(lakh)} Lakh');
  if (thousand > 0) parts.add('${_twoDigits(thousand)} Thousand');
  if (n > 0) parts.add(_threeDigits(n));
  return parts.join(' ');
}
