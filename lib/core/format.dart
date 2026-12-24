import 'package:intl/intl.dart';

final NumberFormat _inr =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final NumberFormat _inrPlain =
    NumberFormat.currency(locale: 'en_IN', symbol: '', decimalDigits: 2);
final NumberFormat _inrCompact =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final NumberFormat _qty = NumberFormat('#,##,##0.###', 'en_IN');

/// ₹1,23,456.78
String inr(num value) => _inr.format(value == 0 ? 0 : value);

/// 1,23,456.78 (no symbol)
String inrPlain(num value) => _inrPlain.format(value == 0 ? 0 : value).trim();

/// ₹1,23,457 (rounded, no paise)
String inrRound(num value) => _inrCompact.format(value == 0 ? 0 : value);

/// Short form for dashboards: ₹1.2L, ₹3.4Cr, ₹12.5K
String inrShort(num value) {
  final v = value.abs();
  final sign = value < 0 ? '-' : '';
  if (v >= 10000000) return '$sign₹${(v / 10000000).toStringAsFixed(2)}Cr';
  if (v >= 100000) return '$sign₹${(v / 100000).toStringAsFixed(2)}L';
  if (v >= 1000) return '$sign₹${(v / 1000).toStringAsFixed(1)}K';
  return '$sign₹${v.toStringAsFixed(0)}';
}

String qtyFmt(num value) => _qty.format(value);

/// A quantity as a plain number for files: 1234.5, never 1,234.5.
String qtyPlain(num value) => _qty.format(value).replaceAll(',', '');

/// Name of a party or account, saying so when it was removed from the lists.
String shownName(String name, bool isActive) => isActive ? name : '$name (removed)';

final DateFormat _date = DateFormat('dd MMM yyyy');
final DateFormat _dateShort = DateFormat('dd/MM/yyyy');
final DateFormat _monthYear = DateFormat('MMM yyyy');

String dateFmt(DateTime d) => _date.format(d);
String dateShort(DateTime d) => _dateShort.format(d);
String monthYear(DateTime d) => _monthYear.format(d);

/// Rounds to 2 decimals, avoiding binary floating point drift.
double round2(num v) => (v * 100).roundToDouble() / 100;

/// Parses user input like "1,250.50" into a double (0 when empty/invalid).
double parseAmount(String? s) {
  if (s == null) return 0;
  final cleaned = s.replaceAll(',', '').replaceAll('₹', '').trim();
  return double.tryParse(cleaned) ?? 0;
}

/// Formats a number for an input field: no trailing ".0".
String numInput(num v) {
  if (v == 0) return '';
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Formats a quantity for an input field. Keeps 3 decimals (125 g of a
/// kilo), as [qtyFmt] shows them.
String qtyInput(num v) {
  if (v == 0) return '';
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Indian financial year (April to March) containing [d].
({DateTime start, DateTime end}) financialYear(DateTime d) {
  final startYear = d.month >= 4 ? d.year : d.year - 1;
  return (
    start: DateTime(startYear, 4, 1),
    end: DateTime(startYear + 1, 3, 31, 23, 59, 59),
  );
}

String fyLabel(DateTime d) {
  final fy = financialYear(d);
  return 'FY ${fy.start.year}-${(fy.end.year % 100).toString().padLeft(2, '0')}';
}
