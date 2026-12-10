import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import 'txn_tile.dart';

/// List of documents, optionally of one type, with search and date filter.
class TxnListScreen extends ConsumerStatefulWidget {
  const TxnListScreen({super.key, this.type, this.onlyOverdue = false});

  final TxnType? type;
  final bool onlyOverdue;

  @override
  ConsumerState<TxnListScreen> createState() => _TxnListScreenState();
}

class _TxnListScreenState extends ConsumerState<TxnListScreen> {
  String _q = '';
  Period? _period;
  TxnType? _typeFilter;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final type = widget.type ?? _typeFilter;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.type == null
            ? 'All transactions'
            : widget.onlyOverdue
                ? 'Overdue invoices'
                : widget.type!.label),
        actions: [
          IconButton(
            tooltip: 'Filter by date',
            icon: Icon(_period == null ? Icons.date_range_outlined : Icons.date_range),
            onPressed: () => setState(() =>
                _period = _period == null ? Period.of(PeriodPreset.thisMonth) : null),
          ),
        ],
      ),
      floatingActionButton: widget.type == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'list-add',
              onPressed: () => openNewTxn(context, widget.type!),
              icon: const Icon(Icons.add),
              label: Text('New ${widget.type!.shortLabel}'),
            ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final q = _q.toLowerCase();
          final list = s.txns.where((t) {
            if (type != null && t.type != type.name) return false;
            if (_period != null && !inRange(t.date, _period!.from, _period!.to)) return false;
            if (widget.onlyOverdue &&
                (t.status != 'active' || payStatus(t, s.dueOf(t)) != PayStatus.overdue)) {
              return false;
            }
            if (q.isEmpty) return true;
            return t.partyName.toLowerCase().contains(q) ||
                docNumber(t).toLowerCase().contains(q) ||
                t.refNo.toLowerCase().contains(q) ||
                t.category.toLowerCase().contains(q) ||
                t.total.toStringAsFixed(2).contains(q);
          }).toList();
          final total = list
              .where((t) => t.status == 'active')
              .fold<double>(0, (a, t) => a + t.total);
          return Column(
            children: [
              if (_period != null)
                PeriodBar(period: _period!, onChanged: (p) => setState(() => _period = p)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SearchBox(
                    hint: 'Search by party, number or amount',
                    onChanged: (v) => setState(() => _q = v.trim())),
              ),
              if (widget.type == null)
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: const Text('All'),
                          selected: _typeFilter == null,
                          onSelected: (_) => setState(() => _typeFilter = null),
                        ),
                      ),
                      for (final t in TxnType.values)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ChoiceChip(
                            label: Text(t.shortLabel),
                            selected: _typeFilter == t,
                            onSelected: (_) => setState(() => _typeFilter = t),
                          ),
                        ),
                    ],
                  ),
                ),
              if (type != null && list.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      Text('${list.length} entries'),
                      const Spacer(),
                      Text('Total ${inr(total)}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              Expanded(
                child: list.isEmpty
                    ? EmptyState(
                        icon: type == null ? Icons.receipt_long : iconFor(type),
                        title: 'Nothing here yet',
                        message: type == null
                            ? 'Transactions you create will show here.'
                            : 'Create your first ${type.shortLabel.toLowerCase()} with the button below.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                        itemBuilder: (_, i) =>
                            TxnTile(txn: list[i], snapshot: s, showType: widget.type == null),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
