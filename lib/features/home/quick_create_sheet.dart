import 'package:material_ui/material_ui.dart';

import '../../data/txn_type.dart';
import '../nav.dart';
import '../transactions/txn_tile.dart';

Future<void> showQuickCreate(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => const QuickCreateSheet(),
    );

class QuickCreateSheet extends StatelessWidget {
  const QuickCreateSheet({super.key});

  @override
  Widget build(BuildContext context) {
    Widget group(String title, List<TxnType> types) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Text(title, style: Theme.of(context).textTheme.titleSmall),
            ),
            QuickActionGrid(types: types, onPicked: (t) {
              Navigator.pop(context);
              openNewTxn(context, t);
            }),
          ],
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            group('Sale', [
              TxnType.saleInvoice,
              TxnType.paymentIn,
              TxnType.estimate,
              TxnType.deliveryChallan,
              TxnType.saleReturn,
            ]),
            group('Purchase', [
              TxnType.purchaseBill,
              TxnType.paymentOut,
              TxnType.purchaseOrder,
              TxnType.purchaseReturn,
            ]),
            group('Others', [TxnType.expense, TxnType.otherIncome, TxnType.transfer]),
          ],
        ),
      ),
    );
  }
}

class QuickActionGrid extends StatelessWidget {
  const QuickActionGrid({super.key, required this.types, required this.onPicked, this.extra});

  final List<TxnType> types;
  final ValueChanged<TxnType> onPicked;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      for (final t in types)
        _QuickTile(
          icon: iconFor(t),
          color: colorFor(t),
          label: t.shortLabel,
          onTap: () => onPicked(t),
        ),
      ?extra,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: LayoutBuilder(builder: (context, c) {
        final perRow = c.maxWidth > 1000 ? 8 : (c.maxWidth > 600 ? 6 : 4);
        final w = c.maxWidth / perRow;
        return Wrap(
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      }),
    );
  }
}

class QuickTileData {
  const QuickTileData(this.icon, this.color, this.label, this.onTap);
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.icon, required this.color, required this.label, required this.onTap});
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: color),
              ),
              const SizedBox(height: 6),
              Text(label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      );
}

/// A tile for arbitrary actions shown alongside document types.
class QuickExtraTile extends StatelessWidget {
  const QuickExtraTile({super.key, required this.data});
  final QuickTileData data;

  @override
  Widget build(BuildContext context) =>
      _QuickTile(icon: data.icon, color: data.color, label: data.label, onTap: data.onTap);
}
