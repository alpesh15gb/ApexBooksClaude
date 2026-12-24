import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/lock_screen.dart';
import '../../data/app_lock.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';

/// Settings > App lock: set, change or turn off the PIN.
class AppLockScreen extends ConsumerWidget {
  const AppLockScreen({super.key});

  Future<void> _set(BuildContext context, AppLock lock) async {
    if (lock.enabled && !await _askCurrent(context, lock)) return;
    if (!context.mounted) return;
    final pin = await push<String>(context, const _ChoosePin());
    if (pin == null) return;
    await lock.setPin(pin);
    if (context.mounted) showSnack(context, 'App lock is on');
  }

  Future<void> _turnOff(BuildContext context, AppLock lock) async {
    if (!await _askCurrent(context, lock)) return;
    await lock.clear();
    if (context.mounted) showSnack(context, 'App lock is off');
  }

  Future<bool> _askCurrent(BuildContext context, AppLock lock) async =>
      await push<bool>(context, _CurrentPin(lock: lock)) ?? false;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    if (lock == null) return const SizedBox.shrink();
    final sync = ref.watch(syncServiceProvider);
    Widget point(IconData icon, String title, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: context.cs.primary),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.tt.titleSmall),
                const SizedBox(height: 2),
                Text(text, style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
              ]),
            ),
          ]),
        );
    return ListenableBuilder(
      listenable: Listenable.merge([lock, ?sync]),
      builder: (context, _) => AppPage(
        title: 'App lock',
        subtitle: 'Ask for a PIN before showing your books',
        maxWidth: 640,
        children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                IconBadge(lock.enabled ? Icons.lock_rounded : Icons.lock_open_rounded,
                    color: lock.enabled ? AppColors.positive : AppColors.brand, size: 48),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(lock.enabled ? 'App lock is on' : 'App lock is off', style: context.tt.titleMedium),
                    const SizedBox(height: 2),
                    Text('Asked when ApexBooks starts, and after a minute in the background.',
                        style: context.tt.bodySmall),
                  ]),
                ),
              ]),
              const SizedBox(height: Space.lg),
              FilledButton(
                key: const Key('lock-set'),
                onPressed: () => _set(context, lock),
                child: Text(lock.enabled ? 'Change PIN' : 'Set a PIN'),
              ),
              if (lock.enabled) ...[
                const SizedBox(height: Space.sm),
                OutlinedButton(
                  key: const Key('lock-off'),
                  onPressed: () => _turnOff(context, lock),
                  child: const Text('Turn off'),
                ),
              ],
            ]),
          ),
          const SizedBox(height: Space.lg),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Good to know', style: context.tt.titleMedium),
              const SizedBox(height: Space.xs),
              point(Icons.visibility_off_rounded, 'It hides the screen',
                  "It keeps people who pick up this device out of your books. It doesn't encrypt them: someone who "
                      "can copy the files on this device could still read them. Use the device's own lock too."),
              point(Icons.phone_android_rounded, 'Only on this device',
                  'Your other devices are not locked, and each one can have its own PIN.'),
              point(
                  Icons.help_outline_rounded,
                  'If you forget the PIN',
                  (sync?.canConfirmAccount ?? false)
                      ? 'You can turn the lock off with the password of your ApexBooks account. That needs the internet.'
                      : "These books aren't in an ApexBooks account, so the only way back is to install ApexBooks again "
                          'and restore a backup. Make a backup first, or sign in to an account.'),
            ]),
          ),
        ],
      ),
    );
  }
}

class _PinPage extends StatelessWidget {
  const _PinPage({required this.title, required this.text, required this.pad});
  final String title;
  final String text;
  final Widget pad;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('App lock')),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(children: [
                  Text(title, style: context.tt.titleLarge, textAlign: TextAlign.center),
                  const SizedBox(height: Space.xs),
                  Text(text, style: context.tt.bodyMedium, textAlign: TextAlign.center),
                  const SizedBox(height: Space.lg),
                  pad,
                ]),
              ),
            ),
          ),
        ),
      );
}

class _CurrentPin extends StatefulWidget {
  const _CurrentPin({required this.lock});
  final AppLock lock;

  @override
  State<_CurrentPin> createState() => _CurrentPinState();
}

class _CurrentPinState extends State<_CurrentPin> {
  String? _error;

  @override
  Widget build(BuildContext context) => _PinPage(
        title: 'Enter your current PIN',
        text: 'To make sure it is you.',
        pad: PinPad(
          lock: widget.lock,
          length: widget.lock.pinLength,
          error: _error,
          onPin: (pin) async {
            final ok = await widget.lock.check(pin);
            if (!context.mounted) return ok;
            if (ok) {
              Navigator.pop(context, true);
            } else {
              setState(() => _error = wrongPin(widget.lock));
            }
            return ok;
          },
        ),
      );
}

class _ChoosePin extends StatefulWidget {
  const _ChoosePin();

  @override
  State<_ChoosePin> createState() => _ChoosePinState();
}

class _ChoosePinState extends State<_ChoosePin> {
  String? _first;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final again = _first != null;
    return _PinPage(
      title: again ? 'Enter it again' : 'Choose a PIN',
      text: again ? 'So a slip of the finger does not lock you out.' : 'Use 4 to 6 digits.',
      pad: PinPad(
        key: ValueKey(again),
        length: _first?.length,
        action: 'Next',
        error: _error,
        onPin: (pin) async {
          if (!again) {
            setState(() {
              _first = pin;
              _error = null;
            });
            return true;
          }
          if (pin == _first) {
            Navigator.pop(context, pin);
            return true;
          }
          setState(() {
            _first = null;
            _error = "The two PINs weren't the same. Choose one again.";
          });
          return false;
        },
      ),
    );
  }
}
