import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'companies.dart';

/// The PIN lock of this device. Null when the app runs without one (tests).
final appLockProvider = Provider<AppLock?>((_) => null);

/// An optional PIN asked at start and after a minute in the background. It
/// hides the screen; it doesn't encrypt the books. It is kept beside the list
/// of companies on this device, never in the books, so it is never synced.
class AppLock extends ChangeNotifier {
  AppLock(this._store, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final CompanyStore _store;
  final DateTime Function() _now;

  static const pinKey = 'lock.pin';
  static const failsKey = 'lock.fails';
  static const minLength = 4;
  static const maxLength = 6;
  static const awayFor = Duration(minutes: 1);

  /// Wrong tries before the wait starts. It doubles with every further one.
  static const freeTries = 5;
  static const _firstWait = Duration(seconds: 30);
  static const _longestWait = Duration(hours: 1);
  static const _rounds = 5000;

  Map<String, dynamic>? _pin;
  int _fails = 0;
  DateTime? _until;
  DateTime? _hiddenAt;
  bool _locked = false;

  bool get enabled => _pin != null;
  bool get locked => _locked;
  int get pinLength => (_pin?['length'] as int?) ?? minLength;

  /// How long until the next try is allowed.
  Duration get wait {
    final until = _until;
    if (until == null) return Duration.zero;
    final left = until.difference(_now());
    // More than the longest wait means the clock was turned back.
    return left.isNegative ? Duration.zero : (left > _longestWait ? _longestWait : left);
  }

  /// Tries left before the wait starts.
  int get triesLeft => max(0, freeTries - _fails);

  Future<void> load() async {
    try {
      final raw = await _store.getMeta(pinKey);
      _pin = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
      final fails = await _store.getMeta(failsKey);
      if (fails != null) {
        final m = jsonDecode(fails) as Map<String, dynamic>;
        _fails = m['fails'] as int;
        _until = DateTime.tryParse('${m['until']}');
      }
    } catch (e) {
      debugPrint('Could not read the app lock: $e');
    }
    _locked = enabled;
  }

  static bool isValidPin(String pin) => RegExp('^\\d{$minLength,$maxLength}\$').hasMatch(pin);

  Future<void> setPin(String pin) async {
    assert(isValidPin(pin));
    final random = Random.secure();
    final salt = base64Encode([for (var i = 0; i < 16; i++) random.nextInt(256)]);
    _pin = {'salt': salt, 'rounds': _rounds, 'length': pin.length, 'hash': _hash(pin, salt, _rounds)};
    await _store.setMeta(pinKey, jsonEncode(_pin));
    await _setFails(0);
    notifyListeners();
  }

  /// Whether [pin] is right. A wrong one counts towards the wait, and
  /// nothing is accepted while waiting.
  Future<bool> check(String pin) async {
    final p = _pin;
    if (p == null) return true;
    if (wait > Duration.zero) return false;
    if (_hash(pin, p['salt'] as String, p['rounds'] as int) == p['hash']) {
      await _setFails(0);
      return true;
    }
    await _setFails(_fails + 1);
    notifyListeners();
    return false;
  }

  Future<bool> unlock(String pin) async {
    if (!await check(pin)) return false;
    _locked = false;
    notifyListeners();
    return true;
  }

  /// Turns the lock off.
  Future<void> clear() async {
    _pin = null;
    _locked = false;
    await _store.setMeta(pinKey, null);
    await _setFails(0);
    notifyListeners();
  }

  /// The app left the screen.
  void hidden() => _hiddenAt ??= _now();

  /// The app is back on the screen.
  void shown() {
    final at = _hiddenAt;
    _hiddenAt = null;
    if (!enabled || _locked || at == null) return;
    final away = _now().difference(at);
    if (away < awayFor && !away.isNegative) return;
    _locked = true;
    notifyListeners();
  }

  Future<void> _setFails(int n) async {
    _fails = n;
    _until = null;
    if (n >= freeTries) {
      final wait = _firstWait * pow(2, min(n - freeTries, 7)).toInt();
      _until = _now().add(wait > _longestWait ? _longestWait : wait);
    }
    await _store.setMeta(failsKey, n == 0 ? null : jsonEncode({'fails': n, 'until': _until?.toIso8601String()}));
  }

  /// PBKDF2 with HMAC-SHA256, one block.
  static String _hash(String pin, String salt, int rounds) {
    final hmac = Hmac(sha256, utf8.encode(pin));
    var u = hmac.convert([...base64Decode(salt), 0, 0, 0, 1]).bytes;
    final out = List.of(u);
    for (var i = 1; i < rounds; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return base64Encode(out);
  }
}
