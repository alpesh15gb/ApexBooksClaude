import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../items/item_form_screen.dart';
import '../nav.dart';
import '../parties/party_form_screen.dart';
import 'doc_draft.dart';

/// Result of picking a party. [cashSale] means no party (walk-in customer).
class PartyPick {
  PartyPick.party(this.partyId) : cashSale = false;
  PartyPick.cash() : partyId = null, cashSale = true;
  final int? partyId;
  final bool cashSale;
}

Future<PartyPick?> showPartyPicker(BuildContext context, {required TxnType type}) =>
    showModalBottomSheet<PartyPick>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PartyPickerSheet(type: type),
    );

class _PartyPickerSheet extends ConsumerStatefulWidget {
  const _PartyPickerSheet({required this.type});
  final TxnType type;

  @override
  ConsumerState<_PartyPickerSheet> createState() => _PartyPickerSheetState();
}

class _PartyPickerSheetState extends ConsumerState<_PartyPickerSheet> {
  String _q = '';
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final supplierSide = widget.type.side == TxnSide.purchase;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: AsyncBody(
        value: snap,
        builder: (s) {
          final q = _q.toLowerCase();
          final list = s.parties.where((p) {
            if (!_all) {
              if (supplierSide && p.partyType == 'customer') return false;
              if (!supplierSide && p.partyType == 'supplier') return false;
            }
            return q.isEmpty || p.name.toLowerCase().contains(q) || p.phone.contains(q);
          }).toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Select ${widget.type.partyRole.toLowerCase()}',
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    FilterChip(
                      label: const Text('Show all'),
                      selected: _all,
                      onSelected: (v) => setState(() => _all = v),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: SearchBox(hint: 'Search parties', onChanged: (v) => setState(() => _q = v.trim())),
              ),
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person_add_alt)),
                title: Text(_q.isEmpty ? 'Add new ${widget.type.partyRole.toLowerCase()}' : 'Add "$_q" as new party'),
                onTap: () async {
                  final id = await push<int>(
                      context,
                      PartyFormScreen(
                          initialName: _q.isEmpty ? null : _q,
                          defaultType: supplierSide ? 'supplier' : 'customer'));
                  if (id != null && context.mounted) Navigator.pop(context, PartyPick.party(id));
                },
              ),
              if (widget.type == TxnType.saleInvoice)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.storefront_outlined)),
                  title: const Text('Cash sale'),
                  subtitle: const Text('Walk-in customer, no party ledger'),
                  onTap: () => Navigator.pop(context, PartyPick.cash()),
                ),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final p = list[i];
                    return ListTile(
                      leading: InitialsAvatar(p.name),
                      title: Text(p.name),
                      subtitle: Text([if (p.phone.isNotEmpty) p.phone, if (p.gstin.isNotEmpty) p.gstin].join(' · ')),
                      trailing: BalanceText(s.partyBalance[p.id] ?? 0),
                      onTap: () => Navigator.pop(context, PartyPick.party(p.id)),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Multi-select item picker with quantity steppers.
Future<List<LineDraft>?> showItemPicker(BuildContext context, {required TxnType type}) =>
    showModalBottomSheet<List<LineDraft>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ItemPickerSheet(type: type),
    );

class _ItemPickerSheet extends ConsumerStatefulWidget {
  const _ItemPickerSheet({required this.type});
  final TxnType type;

  @override
  ConsumerState<_ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends ConsumerState<_ItemPickerSheet> {
  String _q = '';
  final Map<int, double> _qty = {};

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final sale = widget.type.usesSalePrice;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.9,
      child: AsyncBody(
        value: snap,
        builder: (s) {
          final q = _q.toLowerCase();
          final list = s.items
              .where((i) =>
                  q.isEmpty ||
                  i.name.toLowerCase().contains(q) ||
                  i.code.toLowerCase() == q ||
                  i.hsn.contains(q))
              .toList();
          final count = _qty.values.where((v) => v > 0).length;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('Add items', style: Theme.of(context).textTheme.titleMedium),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: SearchBox(
                    hint: 'Search by name, code or HSN', onChanged: (v) => setState(() => _q = v.trim())),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      icon: const Icon(Icons.add_box_outlined),
                      label: const Text('New item'),
                      onPressed: () async {
                        final id = await push<int>(
                            context, ItemFormScreen(initialName: _q.isEmpty ? null : _q));
                        if (id != null) setState(() => _qty[id] = (_qty[id] ?? 0) + 1);
                      },
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Custom line'),
                      onPressed: () => Navigator.pop(context, [
                        LineDraft(name: _q.isEmpty ? 'Item' : _q, unit: 'NOS', taxRate: 18),
                      ]),
                    ),
                  ),
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: list.isEmpty
                    ? const EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: 'No items found',
                        message: 'Add a new item or a custom line.')
                    : ListView.separated(
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final i = list[idx];
                          final qty = _qty[i.id] ?? 0;
                          final price = sale ? i.salePrice : i.purchasePrice;
                          final stock = s.stock[i.id] ?? 0;
                          return ListTile(
                            title: Text(i.name),
                            subtitle: Text([
                              inr(price),
                              'GST ${rateLabel(i.taxRate)}',
                              if (i.itemType == 'product') 'Stock ${qtyFmt(stock)} ${i.unit}',
                            ].join(' · ')),
                            onTap: () => setState(() => _qty[i.id] = qty + 1),
                            trailing: qty == 0
                                ? OutlinedButton(
                                    onPressed: () => setState(() => _qty[i.id] = 1),
                                    child: const Text('Add'))
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton.filledTonal(
                                        icon: const Icon(Icons.remove, size: 18),
                                        onPressed: () => setState(() => _qty[i.id] = qty - 1 < 0 ? 0 : qty - 1),
                                      ),
                                      SizedBox(
                                        width: 36,
                                        child: Text(qtyFmt(qty),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(fontWeight: FontWeight.w700)),
                                      ),
                                      IconButton.filledTonal(
                                        icon: const Icon(Icons.add, size: 18),
                                        onPressed: () => setState(() => _qty[i.id] = qty + 1),
                                      ),
                                    ],
                                  ),
                          );
                        },
                      ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: count == 0
                          ? null
                          : () {
                              final lines = <LineDraft>[
                                for (final e in _qty.entries)
                                  if (e.value > 0 && s.itemById[e.key] != null)
                                    LineDraft.fromItem(s.itemById[e.key]!, salePrice: sale, qty: e.value),
                              ];
                              Navigator.pop(context, lines);
                            },
                      child: Text(count == 0 ? 'Select items' : 'Add $count item${count == 1 ? '' : 's'}'),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Picks a cash or bank account.
Future<Account?> showAccountPicker(BuildContext context, List<Account> accounts, {int? selectedId}) =>
    showModalBottomSheet<Account>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final a in accounts)
              ListTile(
                leading: Icon(a.kind == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined),
                title: Text(a.name),
                subtitle: a.kind == 'bank' && a.accountNumber.isNotEmpty ? Text('A/c ${a.accountNumber}') : null,
                trailing: a.id == selectedId ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, a),
              ),
          ],
        ),
      ),
    );
