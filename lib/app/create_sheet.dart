import 'package:material_ui/material_ui.dart';

import '../data/txn_type.dart';
import '../features/nav.dart';
import '../ui/ui.dart';
import '../widgets/responsive.dart';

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
    builder: (ctx) => menu,
  );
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
    ('Money', [TxnType.expense, TxnType.otherIncome, TxnType.transfer]),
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
            Text('Ctrl N for a sale', style: context.tt.bodySmall),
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
                    Text('GST invoice in a few taps', style: TextStyle(fontSize: 12.5, color: Colors.white70)),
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
                  ActionTile(
                    icon: iconFor(t),
                    color: colorFor(t),
                    label: t.shortLabel,
                    onTap: () => go((c) => openNewTxn(c, t)),
                  ),
              ],
            ),
          ],
          SectionHeader('Records', padding: const EdgeInsets.fromLTRB(2, Space.xl, 2, Space.sm)),
          AutoGrid(minItemWidth: 96, spacing: Space.sm, children: [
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
          ]),
        ]),
      ),
    );
  }
}
