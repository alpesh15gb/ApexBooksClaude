import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/books.dart';
import '../data/db.dart';
import '../data/providers.dart';
import '../data/txn_type.dart';
import '../features/companies/company_switcher.dart';
import '../features/nav.dart';
import '../features/reports/reports_screen.dart' show reportCatalog;
import '../ui/ui.dart';
import '../widgets/common.dart';
import 'sections.dart';

/// Search everything and run any action from one box (Ctrl K / Cmd K).
/// Finds parties (name, phone, GSTIN), items (name, code, HSN), documents
/// (number, party, amount) and actions ("new invoice", "go to reports").
Future<void> showCommandPalette(BuildContext context, {BuildContext? host}) => showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (ctx) => _Palette(host: host ?? context),
    );

class _Cmd {
  _Cmd({
    required this.group,
    required this.title,
    required this.icon,
    required this.run,
    this.subtitle,
    this.color,
    this.trailing,
  });
  final String group;
  final String title;
  final String? subtitle;
  final IconData icon;
  final Color? color;
  final String? trailing;
  final void Function(BuildContext host) run;
}

class _Palette extends ConsumerStatefulWidget {
  const _Palette({required this.host});
  final BuildContext host;

  @override
  ConsumerState<_Palette> createState() => _PaletteState();
}

class _PaletteState extends ConsumerState<_Palette> {
  final _q = TextEditingController();
  final _scroll = ScrollController();
  int _sel = 0;

  @override
  void dispose() {
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<_Cmd> _results(BooksSnapshot? snap) {
    final q = _q.text.trim().toLowerCase();
    bool hit(String s) => s.toLowerCase().contains(q);
    final out = <_Cmd>[];
    final companies = ref.read(companyManagerProvider);

    final actions = <_Cmd>[
      for (final t in TxnType.values)
        _Cmd(
          group: 'Create',
          title: 'New ${t.label.toLowerCase()}',
          icon: iconFor(t),
          color: colorFor(t),
          trailing: createShortcutLabel(t),
          run: (h) => openNewTxn(h, t),
        ),
      _Cmd(group: 'Create', title: 'New party', icon: Icons.person_add_alt_1_rounded, color: AppColors.sky, run: (h) => openNewParty(h)),
      _Cmd(group: 'Create', title: 'New item', icon: Icons.add_box_rounded, color: AppColors.violet, run: (h) => openNewItem(h)),
      for (final s in AppSection.values.where((s) => s != AppSection.more))
        _Cmd(group: 'Go to', title: s.label, icon: s.icon, run: (h) => goSection(h, s)),
      if (companies != null) ...[
        for (final c in companies.companies.where((c) => c.id != companies.current.id))
          _Cmd(
            group: 'Companies',
            title: 'Switch to ${c.displayName}',
            icon: Icons.swap_horiz_rounded,
            color: AppColors.brand,
            run: (h) => openCompany(h, companies, c.id),
          ),
        _Cmd(
          group: 'Companies',
          title: 'Add company',
          icon: Icons.add_business_rounded,
          color: AppColors.brand,
          run: (h) => addCompany(h, companies),
        ),
      ],
    ];

    if (q.isEmpty) {
      out.addAll(actions.where((a) =>
          a.title == 'New sale invoice' ||
          a.title == 'New payment in' ||
          a.title == 'New purchase bill' ||
          a.title == 'New expense' ||
          a.title == 'New party' ||
          a.group == 'Go to'));
      if (snap != null) {
        for (final t in snap.txns.take(5)) {
          out.add(_txnCmd(t, 'Recent'));
        }
      }
      return out;
    }

    out.addAll(actions.where((a) => hit(a.title)).take(6));
    out.addAll(reportCatalog.where((r) => r.matches(q)).take(6).map((r) => _Cmd(
          group: 'Reports',
          title: r.title,
          subtitle: r.description,
          icon: r.icon,
          color: r.color,
          run: r.open,
        )));
    if (snap == null) return out;
    out.addAll(snap.parties
        .where((p) => hit(p.name) || hit(p.phone) || hit(p.gstin))
        .take(6)
        .map((p) {
      final bal = snap.partyBalance[p.id] ?? 0;
      return _Cmd(
        group: 'Parties',
        title: p.name,
        subtitle: [if (p.phone.isNotEmpty) p.phone, if (p.gstin.isNotEmpty) p.gstin].join(', '),
        icon: Icons.person_rounded,
        color: AppColors.sky,
        trailing: bal.abs() < 0.01 ? null : '${bal > 0 ? 'Collect' : 'Pay'} ${inr(bal.abs())}',
        run: (h) => openParty(h, p.id),
      );
    }));
    out.addAll(snap.items.where((i) => hit(i.name) || hit(i.code) || hit(i.hsn)).take(6).map((i) => _Cmd(
          group: 'Items',
          title: i.name,
          subtitle: [if (i.code.isNotEmpty) i.code, if (i.hsn.isNotEmpty) 'HSN ${i.hsn}'].join(', '),
          icon: Icons.inventory_2_rounded,
          color: AppColors.violet,
          trailing: inr(i.salePrice),
          run: (h) => openItem(h, i.id),
        )));
    out.addAll(snap.txns
        .where((t) => hit(docNumber(t)) || hit(t.partyName) || hit(inrPlain(t.total)))
        .take(8)
        .map((t) => _txnCmd(t, 'Documents')));
    return out;
  }

  _Cmd _txnCmd(Txn t, String group) {
    final type = typeOf(t);
    return _Cmd(
      group: group,
      title: '${type.shortLabel} ${docNumber(t)}',
      subtitle: [if (t.partyName.isNotEmpty) t.partyName, dateFmt(t.date)].join(', '),
      icon: iconFor(type),
      color: colorFor(type),
      trailing: inr(t.total),
      run: (h) => openTxn(h, t),
    );
  }

  void _run(_Cmd c) {
    Navigator.of(context).pop();
    c.run(widget.host);
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider).value;
    final results = _results(snap);
    if (_sel >= results.length) _sel = results.isEmpty ? 0 : results.length - 1;

    KeyEventResult onKey(FocusNode _, KeyEvent e) {
      if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
      if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
        setState(() => _sel = (_sel + 1).clamp(0, results.isEmpty ? 0 : results.length - 1));
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
        setState(() => _sel = (_sel - 1).clamp(0, results.isEmpty ? 0 : results.length - 1));
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.enter && results.isNotEmpty) {
        _run(results[_sel]);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final rows = <Widget>[];
    String? lastGroup;
    for (var i = 0; i < results.length; i++) {
      final c = results[i];
      if (c.group != lastGroup) {
        lastGroup = c.group;
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.xs),
          child: Text(c.group,
              style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
        ));
      }
      final sel = i == _sel;
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.sm),
        child: AnimatedContainer(
          duration: Motion.fast,
          decoration: BoxDecoration(
            color: sel ? context.cs.primaryContainer.withValues(alpha: 0.7) : Colors.transparent,
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: ListRow(
            dense: true,
            title: c.title,
            subtitle: (c.subtitle?.isEmpty ?? true) ? null : c.subtitle,
            leading: IconBadge(c.icon, color: c.color, size: 34),
            trailing: c.trailing == null
                ? (sel ? Icon(Icons.keyboard_return_rounded, size: 16, color: context.cs.onSurfaceVariant) : null)
                : Text(c.trailing!, style: context.tt.labelMedium?.copyWith(fontFeatures: tabular)),
            onTap: () => _run(c),
          ),
        ),
      ));
    }

    return Align(
      alignment: const Alignment(0, -0.55),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Material(
          color: context.panel,
          elevation: 0,
          borderRadius: BorderRadius.circular(Radii.xl),
          clipBehavior: Clip.antiAlias,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
            decoration: BoxDecoration(
              color: context.panel,
              borderRadius: BorderRadius.circular(Radii.xl),
              border: Border.all(color: context.line),
              boxShadow: Elevations.e2(Theme.of(context).brightness),
            ),
            child: Focus(
              onKeyEvent: onKey,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.md, Space.md),
                  child: Row(children: [
                    Icon(Icons.search_rounded, color: context.cs.primary),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: TextField(
                        controller: _q,
                        autofocus: true,
                        onChanged: (_) => setState(() => _sel = 0),
                        onSubmitted: (_) {
                          if (results.isNotEmpty) _run(results[_sel]);
                        },
                        style: context.tt.titleMedium,
                        decoration: const InputDecoration(
                          hintText: 'Search parties, items, invoices or type a command',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    const _Kbd('Esc'),
                  ]),
                ),
                Divider(height: 1, color: context.line),
                Flexible(
                  child: results.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(Space.xl),
                          child: EmptyState(
                              icon: Icons.search_off_rounded,
                              title: 'Nothing found',
                              message: 'Try a name, phone number, GSTIN, invoice number or report.'),
                        )
                      : ListView(
                          controller: _scroll,
                          shrinkWrap: true,
                          padding: const EdgeInsets.only(bottom: Space.sm),
                          children: rows,
                        ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 10),
                  decoration: BoxDecoration(
                    color: context.cs.surfaceContainerLow,
                    border: Border(top: BorderSide(color: context.line)),
                  ),
                  child: Row(children: [
                    const _Kbd('↑'),
                    const SizedBox(width: 4),
                    const _Kbd('↓'),
                    const SizedBox(width: 6),
                    Text('to move', style: context.tt.bodySmall),
                    const SizedBox(width: Space.lg),
                    const _Kbd('Enter'),
                    const SizedBox(width: 6),
                    Text('to open', style: context.tt.bodySmall),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Kbd extends StatelessWidget {
  const _Kbd(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: context.panel,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: context.line),
        ),
        child: Text(label, style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
      );
}

/// Keys that start a document, with Alt: Ctrl N and Ctrl P belong to the
/// browser on the web. Macs type letters with Option, so they have none.
const createShortcuts = <TxnType, LogicalKeyboardKey>{
  TxnType.saleInvoice: LogicalKeyboardKey.keyN,
  TxnType.purchaseBill: LogicalKeyboardKey.keyP,
  TxnType.paymentIn: LogicalKeyboardKey.keyR,
  TxnType.paymentOut: LogicalKeyboardKey.keyO,
  TxnType.expense: LogicalKeyboardKey.keyX,
  TxnType.estimate: LogicalKeyboardKey.keyE,
};

bool get createShortcutsOn => defaultTargetPlatform != TargetPlatform.macOS;

/// The shortcut for a new [t] as it is written on this computer, or null.
String? createShortcutLabel(TxnType t) {
  if (t == TxnType.saleInvoice && !kIsWeb) return shortcutLabel('N');
  final key = createShortcutsOn ? createShortcuts[t] : null;
  return key == null ? null : 'Alt ${key.keyLabel}';
}

/// A shortcut as it is written on this computer: "Ctrl K", or "⌘ K" on a Mac.
String shortcutLabel(String key) => defaultTargetPlatform == TargetPlatform.macOS ? '⌘ $key' : 'Ctrl $key';

/// Small keyboard-key label, shared with the sidebar's search button.
class KbdHint extends StatelessWidget {
  const KbdHint(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => _Kbd(label);
}
