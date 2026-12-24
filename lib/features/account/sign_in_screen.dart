import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/shell.dart' show AppLogo;
import '../../data/providers.dart';
import '../../data/sync/sync_api.dart';
import '../../data/sync/sync_service.dart';
import '../../ui/ui.dart';

/// Opens the sign-in screen. True when the user signed in or made an
/// account.
Future<bool> openSignIn(BuildContext context, {bool create = false, NavigatorState? navigator}) async =>
    await (navigator ?? Navigator.of(context))
        .push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => SignInScreen(create: create))) ??
    false;

/// Sign in to an ApexBooks account, or make one, so the same books show on
/// every browser and device.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.create = false});

  /// Start on "Create account" instead of "Sign in".
  final bool create;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _code = TextEditingController();
  late bool _create = widget.create;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;
  ServerConfig? _config;

  @override
  void initState() {
    super.initState();
    final sync = ref.read(syncServiceProvider);
    _email.text = sync?.email ?? '';
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    try {
      final c = await sync.serverConfig();
      if (mounted) setState(() => _config = c);
    } catch (_) {
      // Shown when they try to sign in.
    }
  }

  @override
  void dispose() {
    for (final c in [_email, _password, _name, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    final sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_create) {
        await sync.signUp(email: _email.text, password: _password.text, name: _name.text, code: _code.text);
      } else {
        await sync.signIn(email: _email.text, password: _password.text);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on OfflineException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } catch (e) {
      if (mounted) setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final signupClosed = _config != null && !_config!.signup;
    final closed = _create && signupClosed;
    final needsCode = _config?.signupNeedsCode ?? false;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: AppLogo(size: 48)),
                      const SizedBox(height: Space.lg),
                      Text(
                        _create ? 'Create your account' : 'Sign in to ApexBooks',
                        textAlign: TextAlign.center,
                        style: context.tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        _create
                            ? 'Your books are kept on the ApexBooks server, so you can open them from any browser or device.'
                            : 'See the same books on every browser and device.',
                        textAlign: TextAlign.center,
                        style: context.tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: Space.xl),
                      if (closed)
                        Container(
                          key: const Key('signup-closed'),
                          padding: const EdgeInsets.all(Space.lg),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(Radii.md),
                          ),
                          child: Text(
                            'This ApexBooks server is not taking new accounts. '
                            'Ask the person who runs it to open sign-up or to make an account for you. '
                            'Your books stay on this device until then.',
                            style: context.tt.bodyMedium,
                          ),
                        ),
                      if (_create && !closed) ...[
                        TextFormField(
                          key: const Key('signin-name'),
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.name],
                          decoration: const InputDecoration(
                            labelText: 'Your name',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                        ),
                        const SizedBox(height: Space.md),
                      ],
                      if (!closed) ...[
                      TextFormField(
                        key: const Key('signin-email'),
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.email, AutofillHints.username],
                        inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
                        decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline)),
                        validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v?.trim() ?? '')
                            ? null
                            : 'Enter your email address',
                      ),
                      const SizedBox(height: Space.md),
                      TextFormField(
                        key: const Key('signin-password'),
                        controller: _password,
                        obscureText: !_showPassword,
                        textInputAction: needsCode && _create ? TextInputAction.next : TextInputAction.done,
                        autofillHints: [_create ? AutofillHints.newPassword : AutofillHints.password],
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          helperText: _create ? 'At least 8 characters' : null,
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: _showPassword ? 'Hide password' : 'Show password',
                            icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                            onPressed: () => setState(() => _showPassword = !_showPassword),
                          ),
                        ),
                        validator: (v) => (v ?? '').isEmpty
                            ? 'Enter your password'
                            : _create && v!.length < 8
                            ? 'Use at least 8 characters'
                            : null,
                      ),
                      if (_create && needsCode) ...[
                        const SizedBox(height: Space.md),
                        TextFormField(
                          key: const Key('signin-code'),
                          controller: _code,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: const InputDecoration(
                            labelText: 'Signup code',
                            helperText: 'Ask the owner of this ApexBooks server for it',
                            prefixIcon: Icon(Icons.key_outlined),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: Space.md),
                        Container(
                          key: const Key('signin-error'),
                          padding: const EdgeInsets.all(Space.md),
                          decoration: BoxDecoration(
                            color: AppColors.negative.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(Radii.md),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline_rounded, color: AppColors.negative, size: 20),
                              const SizedBox(width: Space.sm),
                              Expanded(child: Text(_error!, style: context.tt.bodyMedium)),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: Space.lg),
                      GradientButton(
                        key: const Key('signin-submit'),
                        label: _busy ? 'Please wait…' : (_create ? 'Create account' : 'Sign in'),
                        icon: _create ? Icons.person_add_alt_1_rounded : Icons.login_rounded,
                        expand: true,
                        onPressed: _busy ? null : _submit,
                      ),
                      ],
                      const SizedBox(height: Space.md),
                      if (!_create && !signupClosed)
                        TextButton(
                          key: const Key('signin-to-create'),
                          onPressed: () => setState(() {
                            _create = true;
                            _error = null;
                          }),
                          child: const Text('New to ApexBooks? Create an account'),
                        ),
                      if (_create)
                        TextButton(
                          key: const Key('signin-to-signin'),
                          onPressed: () => setState(() {
                            _create = false;
                            _error = null;
                          }),
                          child: const Text('Already have an account? Sign in'),
                        ),
                      if (!_create) ...[
                        const SizedBox(height: Space.sm),
                        Text(
                          "Forgot your password? ApexBooks can't email you a new one. "
                          'Ask the person who runs your ApexBooks server to set it.',
                          textAlign: TextAlign.center,
                          style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One line on how the open company's books stand, for Settings.
String syncSummary(SyncService sync, {DateTime? now}) {
  switch (sync.state) {
    case SyncState.signedOut:
      return sync.message ?? 'Sign in to open your books on any browser or device';
    case SyncState.localOnly:
      return 'This company is only on this device';
    case SyncState.syncing:
      return 'Syncing…';
    case SyncState.synced:
      final at = sync.lastSynced;
      if (at == null) return 'Up to date';
      final mins = (now ?? DateTime.now()).difference(at).inMinutes;
      return mins < 1 ? 'Up to date' : 'Up to date · checked $mins min ago';
    case SyncState.offline:
      return "Offline. Changes are saved here and will sync when you're back online";
    case SyncState.conflict:
      return 'Changed on two devices. Choose which books to keep';
    case SyncState.error:
      return sync.message ?? 'Sync stopped. It will try again shortly';
  }
}
