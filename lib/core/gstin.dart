import 'indian_states.dart';

/// GSTIN helpers: format check, checksum check and state extraction.
class Gstin {
  Gstin._();

  static final RegExp _pattern =
      RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');
  static const String _chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';

  static String normalize(String input) =>
      input.replaceAll(RegExp(r'\s'), '').toUpperCase();

  static bool hasValidFormat(String gstin) => _pattern.hasMatch(normalize(gstin));

  /// Computes the 15th (check) character of a GSTIN from its first 14.
  static String checkChar(String first14) {
    var sum = 0;
    for (var i = 0; i < 14; i++) {
      final value = _chars.indexOf(first14[i]);
      final factor = (i % 2 == 0) ? 1 : 2;
      final product = value * factor;
      sum += (product ~/ 36) + (product % 36);
    }
    final check = (36 - (sum % 36)) % 36;
    return _chars[check];
  }

  /// Full validation: format, known state code and checksum.
  static bool isValid(String input) {
    final g = normalize(input);
    if (!hasValidFormat(g)) return false;
    if (stateByCode(g.substring(0, 2)) == null) return false;
    return checkChar(g.substring(0, 14)) == g[14];
  }

  /// Returns a validation error message or null when valid or empty.
  static String? validate(String? input, {bool required = false}) {
    final g = normalize(input ?? '');
    if (g.isEmpty) return required ? 'GSTIN is required' : null;
    if (g.length != 15) return 'GSTIN must be 15 characters';
    if (!hasValidFormat(g)) return 'GSTIN format looks wrong';
    if (stateByCode(g.substring(0, 2)) == null) return 'Unknown state code';
    if (checkChar(g.substring(0, 14)) != g[14]) {
      return 'GSTIN check digit does not match';
    }
    return null;
  }

  static String? stateCodeOf(String input) {
    final g = normalize(input);
    if (g.length < 2) return null;
    final code = g.substring(0, 2);
    return stateByCode(code) == null ? null : code;
  }

  static String? panOf(String input) {
    final g = normalize(input);
    return g.length >= 12 ? g.substring(2, 12) : null;
  }
}
