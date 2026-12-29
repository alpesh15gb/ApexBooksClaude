import 'package:material_ui/material_ui.dart';

import '../data/txn_type.dart';
import '../features/nav.dart';
import '../ui/ui.dart';
import '../widgets/responsive.dart';
import 'command_palette.dart' show createShortcutLabel;

/// The one place to start anything: every document type, plus a new party
/// or item. A bottom sheet on phones, a centred dialog on desktop.
/// New screens open from [host] (defaults to [context]); the shell passes
/// its content navigator so forms open inside the content pane on desktop.
Future<void> showCreateSheet(BuildContext context, {BuildContext? host}) {
  final menu = _CreateMenu(host: host ?? context);
  if (isWide(context)) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(Space.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 640),
          child: menu,
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => _PhoneCreateMenu(host: host ?? context),
  );
}

/// Phone layout of the Create sheet: the sale invoice first, the next most
/// common jobs as four large tiles, everything else as compact rows.
class _PhoneCreateMenu extends StatelessWidget {
  const _PhoneCreateMenu({required this.host});
  final BuildContext host;

  static const _quick = [TxnType.paymentIn, TxnType.expense, TxnType.purchaseBill, TxnType.estimate];
  static const _rest = [
    TxnType.deliveryChallan,
    TxnType.saleReturn,
    TxnType.paymentOut,
    TxnType.purchaseOrder,
    TxnType.purchaseReturn,
    TxnType.otherIncome,
    TxnType.transfer,
  ];

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    void go(Future<Object?> Function(BuildContext) open) {
      nav.pop();
      open(host);
    }

    Widget row(IconData icon, Color color, String label, VoidCallback onTap) => InkWell(
      borderRadius: BorderRadius.circular(Radii.md),
      onTap: onTap,
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            IconBadge(icon, color: color, size: 34),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );

    final others = <Widget>[
      for (final t in _rest) row(iconFor(t), colorFor(t), t.shortLabel, () => go((c) => openNewTxn(c, t))),
      row(Icons.person_add_alt_1_rounded, AppColors.sky, 'Party', () => go((c) => openNewParty(c))),
      row(Icons.add_box_rounded, AppColors.violet, 'Item', () => go((c) => openNewItem(c))),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Create', style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: Space.md),
          FilledButton.icon(
            key: const Key('create-sale'),
            onPressed: () => go((c) => openNewTxn(c, TxnType.saleInvoice)),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(54),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
              textStyle: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            icon: const Icon(Icons.receipt_long_rounded),
            label: const Text('New sale invoice'),
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              for (final t in _quick)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Radii.md),
                    onTap: () => go((c) => openNewTxn(c, t)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.sm),
                      child: Column(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: colorFor(t).withValues(alpha: context.isDark ? 0.22 : 0.12),
                              borderRadius: BorderRadius.circular(Radii.lg),
                            ),
                            child: Icon(iconFor(t), color: colorFor(t)),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            t.shortLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          Divider(height: 1, color: context.line),
          const SizedBox(height: Space.sm),
          for (var i = 0; i < others.length; i += 2)
            Row(
              children: [
                Expanded(child: others[i]),
                const SizedBox(width: Space.sm),
                Expanded(child: i + 1 < others.length ? others[i + 1] : const SizedBox()),
              ],
            ),
        ],
      ),
    );
  }
}

class _CreateMenu extends StatelessWidget {
  const _CreateMenu({required this.host});
  final BuildContext host;

  static const _groups = <(String, List<TxnType>)>[
    ('Sales', [
      TxnType.saleInvoice,
      TxnType.paymentIn,
      TxnType.estimate,
      TxnType.deliveryChallan,
      TxnType.saleReturn,
    ]),
    ('Purchases', [
      TxnType.purchaseBill,
      TxnType.paymentOut,
      TxnType.purchaseOrder,
      TxnType.purchaseReturn,
    ]),
    ('Money and records', [TxnType.expense, TxnType.otherIncome, TxnType.transfer]),
  ];

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    void go(Future<Object?> Function(BuildContext) open) {
      nav.pop();
      open(host);
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Create', style: context.tt.headlineSmall)),
            if (createShortcutLabel(TxnType.saleInvoice) case final key?)
              Text('$key for a sale', style: context.tt.bodySmall),
          ]),
          const SizedBox(height: Space.md),
          // Hero action: the most common job, one tap.
          Pressable(
            onTap: () => go((c) => openNewTxn(c, TxnType.saleInvoice)),
            child: HeroCard(
              padding: const EdgeInsets.all(Space.lg),
              onTap: () => go((c) => openNewTxn(c, TxnType.saleInvoice)),
              child: Row(children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(Radii.md)),
                  child: const Icon(Icons.bolt_rounded),
                ),
                const SizedBox(width: Space.md),
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('New sale invoice',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('Ready in a few taps', style: TextStyle(fontSize: 12.5, color: Colors.white70)),
                  ]),
                ),
                const Icon(Icons.arrow_forward_rounded),
              ]),
            ),
          ),
          for (final (title, types) in _groups) ...[
            SectionHeader(title, padding: const EdgeInsets.fromLTRB(2, Space.xl, 2, Space.sm)),
            AutoGrid(
              minItemWidth: 96,
              spacing: Space.sm,
              children: [
                for (final t in types)
                  Tooltip(
                    message: createShortcutLabel(t) ?? '',
                    child: ActionTile(
                      icon: iconFor(t),
                      color: colorFor(t),
                      label: t.shortLabel,
                      onTap: () => go((c) => openNewTxn(c, t)),
                    ),
                  ),
                if (types.contains(TxnType.transfer)) ...[
                  ActionTile(
                    icon: Icons.person_add_alt_1_rounded,
                    color: AppColors.sky,
                    label: 'Party',
                    onTap: () => go((c) => openNewParty(c)),
                  ),
                  ActionTile(
                    icon: Icons.add_box_rounded,
                    color: AppColors.violet,
                    label: 'Item',
                    onTap: () => go((c) => openNewItem(c)),
                  ),
                ],
              ],
            ),
          ],
        ]),
      ),
    );
  }
}
