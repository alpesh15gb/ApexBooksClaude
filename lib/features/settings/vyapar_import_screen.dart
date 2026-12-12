import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../companies/company_switcher.dart';

import '../../core/format.dart';
import '../../core/indian_states.dart';
import '../../data/import/vyapar_import.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import 'backup_screen.dart';

/// Brings a business over from a Vyapar backup: choose the file, see what
/// is in it, import, then see how the result compares with Vyapar.
class VyaparImportScreen extends ConsumerStatefulWidget {
  const VyaparImportScreen({super.key, this.firstRun = false});

  /// Opened from setup, when the books are still empty.
  final bool firstRun;

  @override
  ConsumerState<VyaparImportScreen> createState() => _VyaparImportScreenState();
}

enum _Stage { pick, reading, preview, importing, done }

class _VyaparImportScreenState extends ConsumerState<VyaparImportScreen> {
  _Stage _stage = _Stage.pick;
  VyaparImportPlan? _plan;
  ImportReport? _report;
  String? _error;
  String _fileName = '';

  Future<void> _choose() async {
    setState(() => _error = null);
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Choose a Vyapar backup',
        type: FileType.custom,
        allowedExtensions: ['vyb', 'vyp'],
      );
      if (files.isEmpty || !mounted) return;
      setState(() {
        _stage = _Stage.reading;
        _fileName = files.first.name;
      });
      final bytes = await files.first.readAsBytes();
      final plan = await compute(readVyaparBackup, bytes);
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _stage = _Stage.preview;
      });
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _stage = _Stage.pick;
        });
      }
    } catch (e) {
      debugPrint('Vyapar read failed: $e');
      if (mounted) {
        setState(() {
          _error = "Couldn't read that file. Choose the .vyb backup that Vyapar saved and try again.";
          _stage = _Stage.pick;
        });
      }
    }
  }

  Future<void> _import() async {
    final plan = _plan!;
    final snap = ref.read(snapshotProvider).value;
    final hasData = (snap?.txns.isNotEmpty ?? false) || (snap?.allParties.isNotEmpty ?? false) ||
        (snap?.allItems.isNotEmpty ?? false);
    if (hasData) {
      final ok = await confirmDialog(
        context,
        title: 'Replace your ApexBooks data?',
        message: 'Everything currently in ${openBooksLabel(ref.read(companyManagerProvider))} will be replaced by '
            '${plan.businessName}\'s '
            'data from Vyapar. This cannot be undone, so back up first if you might need it.',
        confirm: 'Replace and import',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _stage = _Stage.importing);
    try {
      final db = ref.read(databaseProvider);
      await applyVyaparImport(db, plan);
      final report = await checkVyaparImport(db, plan);
      if (!mounted) return;
      setState(() {
        _report = report;
        _stage = _Stage.done;
      });
    } catch (e) {
      debugPrint('Vyapar import failed: $e');
      if (mounted) {
        setState(() {
          _error = 'The import stopped and nothing was changed. Try again, and if it keeps failing, '
              'send us the error: $e';
          _stage = _Stage.preview;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = switch (_stage) {
      _Stage.pick => _pick(context),
      _Stage.reading => _busy(context, 'Reading $_fileName'),
      _Stage.preview => _preview(context, _plan!),
      _Stage.importing => _busy(context, 'Importing ${_plan!.businessName}'),
      _Stage.done => _done(context, _plan!, _report!),
    };
    return AppPage(
      title: 'Import from Vyapar',
      subtitle: 'Bring your business over in one step',
      maxWidth: 820,
      children: children,
    );
  }

  Widget _errorBox(BuildContext context, String message) => Container(
        margin: const EdgeInsets.only(bottom: Space.lg),
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: AppColors.negative.withValues(alpha: context.isDark ? 0.14 : 0.07),
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.error_outline_rounded, color: AppColors.negative, size: 20),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(message, style: context.tt.bodyMedium)),
        ]),
      );

  List<Widget> _pick(BuildContext context) => [
        if (_error != null) _errorBox(context, _error!),
        FadeSlideIn(
          child: Panel(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const IconBadge(Icons.move_down_rounded, color: AppColors.brand, size: 52, filled: true),
                const SizedBox(width: Space.lg),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Choose your Vyapar backup', style: context.tt.titleLarge),
                    const SizedBox(height: 4),
                    Text('ApexBooks reads the .vyb file and shows you what it found before anything changes.',
                        style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
                  ]),
                ),
              ]),
              const SizedBox(height: Space.xl),
              GradientButton(
                label: 'Choose backup file',
                icon: Icons.folder_open_rounded,
                expand: true,
                onPressed: _choose,
              ),
            ]),
          ),
        ),
        const SizedBox(height: Space.lg),
        FadeSlideIn(
          index: 1,
          child: Panel(
            elevated: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Getting the file from Vyapar', style: context.tt.titleMedium),
              const SizedBox(height: Space.sm),
              for (final (i, text) in [
                'In Vyapar, open the menu and go to Backup/Restore, then Backup to phone or computer.',
                'Vyapar saves a file ending in .vyb. Send it to this device if you made it elsewhere.',
                'Choose that file here. Your Vyapar data stays as it is.',
              ].indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CircleAvatar(
                      radius: 11,
                      backgroundColor: context.cs.primary.withValues(alpha: 0.12),
                      child: Text('${i + 1}', style: context.tt.labelSmall?.copyWith(color: context.cs.primary)),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(child: Text(text, style: context.tt.bodyMedium)),
                  ]),
                ),
            ]),
          ),
        ),
      ];

  List<Widget> _busy(BuildContext context, String label) => [
        Panel(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(children: [
            const LinearProgressIndicator(),
            const SizedBox(height: Space.lg),
            Text(label, style: context.tt.titleMedium),
          ]),
        ),
      ];

  List<Widget> _preview(BuildContext context, VyaparImportPlan plan) {
    final b = plan.business;
    final docs = plan.counts.entries.where((e) => e.key != 'Party opening balances').toList();
    return [
      if (_error != null) _errorBox(context, _error!),
      FadeSlideIn(
        child: Panel(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const IconBadge(Icons.storefront_rounded, color: AppColors.accent, size: 52, filled: true),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(b.name.isEmpty ? 'Your business' : b.name, style: context.tt.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (b.gstin.isNotEmpty) 'GSTIN ${b.gstin}' else 'No GSTIN',
                      if (b.stateCode.isNotEmpty) stateName(b.stateCode),
                    ].join(' · '),
                    style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: Space.lg),
            AutoGrid(minItemWidth: 140, children: [
              _Count(Icons.people_alt_rounded, 'Parties', plan.parties.length, AppColors.brand),
              _Count(Icons.inventory_2_rounded, 'Items', plan.items.length, AppColors.accent),
              _Count(Icons.receipt_long_rounded, 'Documents', plan.documentCount, AppColors.violet),
              _Count(Icons.account_balance_wallet_rounded, 'Accounts', plan.accounts.length, AppColors.sky),
            ]),
            const SizedBox(height: Space.lg),
            Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
              for (final e in docs) Badge2('${e.value} ${e.key}', color: AppColors.inkSoft),
            ]),
          ]),
        ),
      ),
      if (plan.notes.isNotEmpty) ...[
        const SizedBox(height: Space.lg),
        FadeSlideIn(
          index: 1,
          child: Panel(
            elevated: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Good to know', style: context.tt.titleMedium),
              const SizedBox(height: Space.sm),
              for (final n in plan.notes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.info_outline_rounded, size: 18, color: context.cs.primary),
                    const SizedBox(width: Space.md),
                    Expanded(child: Text(n, style: context.tt.bodyMedium)),
                  ]),
                ),
            ]),
          ),
        ),
      ],
      const SizedBox(height: Space.lg),
      FadeSlideIn(
        index: 2,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!widget.firstRun)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Text(
                'Importing replaces everything currently in ${openBooksLabel(ref.watch(companyManagerProvider))}.',
                style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
              ),
            ),
          GradientButton(
            label: 'Import into ApexBooks',
            icon: Icons.download_done_rounded,
            expand: true,
            onPressed: _import,
          ),
          const SizedBox(height: Space.sm),
          Row(children: [
            if (!widget.firstRun)
              TextButton.icon(
                onPressed: () => runBackup(context, ref),
                icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                label: const Text('Back up first'),
              ),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() {
                _plan = null;
                _stage = _Stage.pick;
              }),
              child: const Text('Choose another file'),
            ),
          ]),
        ]),
      ),
    ];
  }

  List<Widget> _done(BuildContext context, VyaparImportPlan plan, ImportReport report) {
    final ok = report.allOk;
    String fmt(ImportCheck c) {
      final whole = c.expected == c.expected.roundToDouble() && c.actual == c.actual.roundToDouble();
      final money = !c.label.startsWith('Documents') && !c.label.contains('whose');
      if (money) return inr(c.actual);
      return whole ? '${c.actual.toInt()} of ${c.expected.toInt()}' : '${c.actual}';
    }

    return [
      FadeSlideIn(
        child: Panel(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconBadge(ok ? Icons.verified_rounded : Icons.rule_rounded,
                  color: ok ? AppColors.positive : AppColors.warning, size: 52, filled: true),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${plan.businessName} is in ApexBooks', style: context.tt.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    ok
                        ? 'Every balance and total below matches what Vyapar had.'
                        : 'Most figures match Vyapar. The ones marked below differ, so check them before you rely on them.',
                    style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
                  ),
                ]),
              ),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: Space.lg),
      FadeSlideIn(
        index: 1,
        child: Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Checked against Vyapar', style: context.tt.titleMedium),
            const SizedBox(height: Space.sm),
            for (final c in report.checks)
              InfoRow(
                c.label,
                c.ok ? fmt(c) : '${fmt(c)} (Vyapar ${c.label.contains('whose') || c.label.startsWith('Documents') ? c.expected.toInt() : inr(c.expected)})',
                color: c.ok ? null : AppColors.negative,
                leading: Icon(c.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                    size: 18, color: c.ok ? AppColors.positive : AppColors.negative),
              ),
            for (final m in report.partyMismatches.take(5))
              Text('${m.name}: Vyapar ${inr(m.expected)}, ApexBooks ${inr(m.actual)}', style: context.tt.bodySmall),
            for (final m in report.stockMismatches.take(5))
              Text('${m.name}: Vyapar ${m.expected}, ApexBooks ${m.actual}', style: context.tt.bodySmall),
          ]),
        ),
      ),
      const SizedBox(height: Space.lg),
      GradientButton(
        label: 'Start using ApexBooks',
        icon: Icons.arrow_forward_rounded,
        expand: true,
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    ];
  }
}

class _Count extends StatelessWidget {
  const _Count(this.icon, this.label, this.value, this.color);
  final IconData icon;
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: color.withValues(alpha: context.isDark ? 0.14 : 0.06),
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(label, style: context.tt.bodySmall)),
          Text('$value', style: context.tt.titleSmall?.copyWith(fontFeatures: tabular)),
        ]),
      );
}
