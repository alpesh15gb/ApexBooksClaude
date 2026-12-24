import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/app_lock.dart';
import '../data/providers.dart';
import '../data/sync/sync_api.dart';
import '../data/sync/sync_service.dart';
import '../ui/ui.dart';
import 'shell.dart' show AppLogo;

/// Covers the app with the PIN screen while it is locked. The app stays as it
/// was underneath, so a half-filled form is still there after unlocking.
class AppLockGate extends ConsumerWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    if (lock == null) return child;
    return ListenableBuilder(
      listenable: lock,
      child: child,
      builder: (context, child) => Stack(fit: StackFit.expand, children: [
        Offstage(
          offstage: lock.locked,
          child: ExcludeFocus(excluding: lock.locked, child: child!),
        ),
        if (lock.locked)
          // Its own navigator, so its dialogs don't open in the hidden app.
          HeroControllerScope.none(
            child: Navigator(
              onGenerateRoute: (_) =>
                  PageRouteBuilder<void>(pageBuilder: (_, _, _) => LockScreen(lock: lock)),
            ),
          ),
      ]),
    );
  }
}

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key, required this.lock});
  final AppLock lock;

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String? _error;

  Future<bool> _unlock(String pin) async {
    if (await widget.lock.unlock(pin)) return true;
    if (mounted) setState(() => _error = wrongPin(widget.lock));
    return false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        key: const Key('lock-screen'),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(children: [
                  const AppLogo(size: 48),
                  const SizedBox(height: Space.lg),
                  Text('Enter your PIN', style: context.tt.titleLarge),
                  const SizedBox(height: Space.md),
                  PinPad(
                    lock: widget.lock,
                    length: widget.lock.pinLength,
                    error: _error,
                    onPin: _unlock,
                  ),
                  const SizedBox(height: Space.sm),
                  TextButton(
                    key: const Key('forgot-pin'),
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => _ForgotDialog(lock: widget.lock, sync: ref.read(syncServiceProvider)),
                    ),
                    child: const Text('Forgot PIN?'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// What to say after a wrong PIN.
String wrongPin(AppLock lock) => switch (lock.triesLeft) {
      0 => 'Wrong PIN.',
      1 => 'Wrong PIN. One more wrong try makes you wait.',
      final n => 'Wrong PIN. $n tries left before you have to wait.',
    };

/// Dots and a number pad. Typing on a keyboard works too.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.onPin, this.lock, this.length, this.error, this.action = 'OK'});

  /// Gets the PIN. The dots are cleared when it returns false.
  final Future<bool> Function(String pin) onPin;

  /// Counts wrong tries: the pad waits while it says so.
  final AppLock? lock;

  /// How many digits to expect: the last one enters it. Null when choosing a
  /// PIN of 4 to 6 digits.
  final int? length;
  final String? error;
  final String action;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  final _focus = FocusNode();
  String _pin = '';
  bool _busy = false;
  Timer? _tick;

  Duration get _wait => widget.lock?.wait ?? Duration.zero;
  bool get _blocked => _busy || _wait > Duration.zero;
  bool get _complete => _pin.length >= (widget.length ?? AppLock.minLength);

  @override
  void initState() {
    super.initState();
    _countDown();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _countDown() {
    _tick?.cancel();
    if (_wait == Duration.zero) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_wait == Duration.zero) t.cancel();
      setState(() {});
    });
  }

  void _digit(String d) {
    if (_blocked || _pin.length >= (widget.length ?? AppLock.maxLength)) return;
    setState(() => _pin += d);
    if (_pin.length == widget.length) _enter();
  }

  void _back() {
    if (!_blocked && _pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _enter() async {
    if (_blocked || !_complete) return;
    setState(() => _busy = true);
    // Lets the last dot show before the PIN is worked out.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      await widget.onPin(_pin);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pin = '';
        });
        _countDown();
      }
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final c = e.character;
    if (c != null && RegExp(r'^\d$').hasMatch(c)) {
      _digit(c);
    } else if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
    } else if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      // A focused button handles its own Enter.
      if (!_focus.hasPrimaryFocus) return KeyEventResult.ignored;
      _enter();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static String _left(Duration d) {
    final s = (d.inMilliseconds / 1000).ceil();
    return s < 60 ? '$s ${s == 1 ? 'second' : 'seconds'}' : '${(s / 60).ceil()} ${s <= 60 ? 'minute' : 'minutes'}';
  }

  @override
  Widget build(BuildContext context) {
    final wait = _wait;
    final text = wait > Duration.zero ? 'Too many wrong tries. Try again in ${_left(wait)}.' : widget.error;
    Widget key(Widget child, {Key? key, String? label, VoidCallback? onTap}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Semantics(
              button: true,
              label: label,
              excludeSemantics: label != null,
              onTap: label == null ? null : onTap,
              child: Material(
                color: context.cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(Radii.lg),
                child: InkWell(
                  key: key,
                  canRequestFocus: false,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  onTap: onTap,
                  child: SizedBox(height: 60, child: Center(child: child)),
                ),
              ),
            ),
          ),
        );
    Widget digit(String d) => key(Text(d, style: context.tt.titleLarge),
        key: ValueKey('pin-$d'), onTap: _blocked ? null : () => _digit(d));
    const gap = Expanded(child: SizedBox());

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          label: '${_pin.length} digits entered',
          child: SizedBox(
            height: 28,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < (widget.length ?? AppLock.maxLength); i++)
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 7),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _pin.length ? context.cs.primary : null,
                    border: Border.all(
                      // The last two are optional while choosing a PIN.
                      color: widget.length == null && i >= AppLock.minLength
                          ? context.line
                          : context.cs.onSurfaceVariant,
                      width: 1.5,
                    ),
                  ),
                ),
            ]),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: Text(text ?? '',
                  key: const Key('pin-message'),
                  textAlign: TextAlign.center,
                  style: context.tt.bodyMedium?.copyWith(color: context.cs.error)),
            ),
          ),
        ),
        for (final row in const ['123', '456', '789'])
          Row(children: [for (final d in row.split('')) digit(d)]),
        Row(children: [
          key(const Icon(Icons.backspace_outlined),
              key: const Key('pin-back'), label: 'Delete the last digit', onTap: _pin.isEmpty || _blocked ? null : _back),
          digit('0'),
          if (widget.length != null)
            gap
          else
            key(Text(widget.action, style: context.tt.titleMedium?.copyWith(color: _complete ? context.cs.primary : context.cs.outline)),
                key: const Key('pin-ok'), onTap: _complete && !_blocked ? _enter : null),
        ]),
      ]),
    );
  }
}

/// The way back in without the PIN: signing in again to the account these
/// books belong to. Without one, only a backup helps.
class _ForgotDialog extends StatefulWidget {
  const _ForgotDialog({required this.lock, this.sync});
  final AppLock lock;
  final SyncService? sync;

  @override
  State<_ForgotDialog> createState() => _ForgotDialogState();
}

class _ForgotDialogState extends State<_ForgotDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  /// "r***@example.com": enough for the owner, less for anyone else.
  static String _masked(String email) {
    final at = email.indexOf('@');
    return at < 1 ? email : '${email[0]}***${email.substring(at)}';
  }

  Future<void> _submit() async {
    if (_busy || _password.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.sync!.confirmAccount(_password.text);
      await widget.lock.clear();
    } on OfflineException {
      _error = "Couldn't reach the ApexBooks server. Try again when you're online.";
    } on ApiException catch (e) {
      _error = e.message;
    } catch (e) {
      debugPrint('Removing the PIN failed: $e');
      _error = 'Something went wrong. Please try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final sync = widget.sync;
    final account = sync != null && sync.canConfirmAccount;
    return AlertDialog(
      title: const Text('Forgot your PIN?'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(account
                ? 'Enter the password of the ApexBooks account ${_masked(sync.email!)}. That turns the lock off, '
                    'and you can set a new PIN in Settings.'
                : "These books aren't in an ApexBooks account, so there is no other way to check that it's you. "
                    'Try the PINs you usually use. If none works, remove ApexBooks and its data from this device, '
                    'install it again and restore your last backup. Anything that is not in a backup is lost.'),
            if (account) ...[
              const SizedBox(height: Space.lg),
              TextField(
                key: const Key('forgot-password'),
                controller: _password,
                obscureText: true,
                autofocus: true,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(labelText: 'Password', errorText: _error, errorMaxLines: 3),
                onSubmitted: (_) => _submit(),
              ),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(account ? 'Cancel' : 'Close')),
        if (account)
          FilledButton(
            key: const Key('forgot-submit'),
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Please wait…' : 'Turn off the lock'),
          ),
      ],
    );
  }
}
