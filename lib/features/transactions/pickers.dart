import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../items/item_form_screen.dart';
import '../nav.dart';
import '../parties/party_form_screen.dart';
import '../sales/sales_logic.dart';
import 'doc_draft.dart';

/// Result of picking a party. [cashSale] means no party (walk-in customer),
/// [name] a plain name on an estimate.
class PartyPick {
  PartyPick.party(this.partyId) : cashSale = false, name = null;
  PartyPick.cash() : partyId = null, cashSale = true, name = null;
  PartyPick.named(this.name) : partyId = null, cashSale = false;
  final String? name;
  final int? partyId;
  final bool cashSale;
}

Future<T?> _sheet<T>(BuildContext context, Widget child, {double height = 0.88}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => SizedBox(height: MediaQuery.sizeOf(ctx).height * height, child: child),
    );

const _headerPad = EdgeInsets.fromLTRB(Space.sm, Space.lg, Space.sm, Space.xs);

/// Party picker: search, recent parties first, add a new one with just a
/// name, bill or refund in cash without an account, or use just a name on an
/// estimate. [query] is searched for from the start.
Future<PartyPick?> showPartyPicker(BuildContext context, {required TxnType type, String query = ''}) =>
    _sheet<PartyPick>(context, _PartyPickerSheet(type: type, query: query));

class _PartyPickerSheet extends ConsumerStatefulWidget {
  const _PartyPickerSheet({required this.type, required this.query});
  final TxnType type;
  final String query;

  @override
  ConsumerState<_PartyPickerSheet> createState() => _PartyPickerSheetState();
}

class _PartyPickerSheetState extends ConsumerState<_PartyPickerSheet> {
  late final _search = TextEditingController(text: widget.query);
  late String _q = widget.query;
  bool _all = false;
  bool _adding = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _supplierSide => widget.type.side == TxnSide.purchase;
  String get _role => widget.type.partyRole.toLowerCase();

  /// Adds a party with only its name; the rest can be filled in later.
  Future<void> _quickAdd() async {
    final name = _q.trim();
    if (name.isEmpty || _adding) return;
    setState(() => _adding = true);
    final business = await ref.read(businessProvider.future);
    final id = await ref.read(partyRepoProvider).save(PartiesCompanion.insert(
          name: name,
          partyType: Value(_supplierSide ? 'supplier' : 'customer'),
          stateCode: Value(business.stateCode),
        ));
    if (mounted) Navigator.pop(context, PartyPick.party(id));
  }

  Future<void> _fullForm() async {
    final id = await push<int>(
        context,
        PartyFormScreen(
            initialName: _q.isEmpty ? null : _q, defaultType: _supplierSide ? 'supplier' : 'customer'));
    if (id != null && mounted) Navigator.pop(context, PartyPick.party(id));
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      builder: (s) {
        final q = _q.toLowerCase();
        bool fits(Party p) {
          if (!_all) {
            if (_supplierSide && p.partyType == 'customer') return false;
            if (!_supplierSide && p.partyType == 'supplier') return false;
          }
          return q.isEmpty ||
              p.name.toLowerCase().contains(q) ||
              p.phone.contains(q) ||
              p.gstin.toLowerCase().contains(q);
        }

        final recentIds = q.isEmpty ? recentPartyIds(s.txns, widget.type.side) : const <int>[];
        final recent = [for (final id in recentIds) ?s.partyById[id]].where(fits).toList();
        final rest = s.parties.where((p) => fits(p) && !recentIds.contains(p.id)).toList();
        final exact = s.parties.any((p) => p.name.toLowerCase() == q);

        Widget row(Party p) => ListRow(
              leading: InitialsAvatar(p.name),
              title: p.name,
              subtitle: [if (p.phone.isNotEmpty) p.phone, if (p.gstin.isNotEmpty) p.gstin].join(' · '),
              trailing: BalanceText(s.partyBalance[p.id] ?? 0),
              onTap: () => Navigator.pop(context, PartyPick.party(p.id)),
            );

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Select $_role',
                        style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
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
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.sm),
              child: SearchPill(
                hint: 'Search by name, phone or GSTIN',
                controller: _search,
                autofocus: true,
                onChanged: (v) => setState(() => _q = v.trim()),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.lg),
                children: [
                  if (_q.isNotEmpty && !exact)
                    Panel(
                      padding: EdgeInsets.zero,
                      margin: const EdgeInsets.only(bottom: Space.sm),
                      color: AppColors.brand.withValues(alpha: 0.06),
                      child: ListRow(
                        leading: const IconBadge(Icons.person_add_alt_1, color: AppColors.brand),
                        title: 'Add "$_q"',
                        subtitle: 'New $_role with just the name. Add details later.',
                        trailing: _adding
                            ? const SizedBox(
                                width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : TextButton(onPressed: _fullForm, child: const Text('Full form')),
                        onTap: _quickAdd,
                      ),
                    )
                  else if (_q.isEmpty)
                    ListRow(
                      leading: const IconBadge(Icons.person_add_alt_1, color: AppColors.brand),
                      title: 'Add new $_role',
                      subtitle: 'Or type a name above to add it in one tap',
                      onTap: _fullForm,
                    ),
                  if (widget.type == TxnType.estimate && _q.isNotEmpty && !exact)
                    ListRow(
                      key: const Key('name-only'),
                      leading: const IconBadge(Icons.person_outline_rounded, color: AppColors.accent),
                      title: 'Use "$_q" on this estimate only',
                      subtitle: 'Just a name, not added to your customers',
                      onTap: () => Navigator.pop(context, PartyPick.named(_q)),
                    ),
                  if (widget.type.canBeCash && _q.isEmpty)
                    ListRow(
                      leading: const IconBadge(Icons.storefront_outlined, color: AppColors.accent),
                      title: widget.type.cashName,
                      subtitle: switch (widget.type) {
                        TxnType.saleReturn => 'Money given back now, no customer account',
                        TxnType.purchaseReturn => 'Money received back now, no supplier account',
                        TxnType.purchaseBill => 'Paid now, no supplier account',
                        _ => 'Walk-in customer, no party ledger',
                      },
                      onTap: () => Navigator.pop(context, PartyPick.cash()),
                    ),
                  if (recent.isNotEmpty) ...[
                    const SectionHeader('Recent', padding: _headerPad),
                    for (final p in recent) row(p),
                  ],
                  if (rest.isNotEmpty) ...[
                    SectionHeader(recent.isEmpty ? 'All' : 'Everyone else', padding: _headerPad),
                    for (final p in rest) row(p),
                  ],
                  if (recent.isEmpty && rest.isEmpty && _q.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(Space.xl),
                      child: Text('No ${_role}s match "$_q".',
                          textAlign: TextAlign.center,
                          style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Multi-select item picker: search, recent items first, quantity steppers
/// and a running total. Returns the picked lines, or null when closed.
Future<List<LineDraft>?> showItemPicker(BuildContext context, {required TxnType type, bool gst = true}) =>
    _sheet<List<LineDraft>>(context, _ItemPickerSheet(type: type, gst: gst), height: 0.92);

class _ItemPickerSheet extends ConsumerStatefulWidget {
  const _ItemPickerSheet({required this.type, required this.gst});

  /// Off for a business that isn't registered for GST.
  final bool gst;
  final TxnType type;

  @override
  ConsumerState<_ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends ConsumerState<_ItemPickerSheet> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _q = '';
  final Map<int, double> _qty = {};

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _newItem() async {
    final id = await push<int>(context, ItemFormScreen(initialName: _q.isEmpty ? null : _q));
    if (id != null && mounted) _set(id, (_qty[id] ?? 0) + 1);
  }

  /// A scanner types the item's code and presses Enter: adds that item.
  void _scanned(List<Item> items) {
    final code = _q.trim().toLowerCase();
    if (code.isEmpty) return;
    final hits = items.where((i) => i.code.toLowerCase() == code).toList();
    if (hits.length != 1) return;
    _set(hits.single.id, (_qty[hits.single.id] ?? 0) + 1);
    _search.clear();
    setState(() => _q = '');
    _searchFocus.requestFocus();
  }

  void _set(int id, double q) => setState(() => _qty[id] = q < 0 ? 0 : q);

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final lately = ref.watch(recentItemsProvider(widget.type.side)).value ?? const <int>[];
    final sale = widget.type.usesSalePrice;
    return AsyncBody(
      value: snap,
      builder: (s) {
        final q = _q.toLowerCase();
        bool fits(Item i) =>
            q.isEmpty || i.name.toLowerCase().contains(q) || i.code.toLowerCase() == q || i.hsn.contains(q);
        final recentIds = q.isEmpty ? lately.take(6).toList() : const <int>[];
        final recent = [for (final id in recentIds) ?s.itemById[id]].where(fits).toList();
        final rest = s.items.where((i) => fits(i) && !recentIds.contains(i.id)).toList();
        final picked = _qty.entries.where((e) => e.value > 0 && s.itemById[e.key] != null).toList();
        var total = 0.0;
        LineDraft line(MapEntry<int, double> e) {
          final l = LineDraft.fromItem(s.itemById[e.key]!, salePrice: sale, qty: e.value);
          return widget.gst ? l : (l..taxRate = 0);
        }

        for (final e in picked) {
          total += line(e).calc(false).total;
        }

        Widget row(Item i) {
          final qty = _qty[i.id] ?? 0;
          final price = sale ? i.salePrice : i.purchasePrice;
          final stock = s.stock[i.id] ?? 0;
          final out = i.itemType == 'product' && stock <= 0;
          return ListRow(
            leading: IconBadge(i.itemType == 'service' ? Icons.handyman_outlined : Icons.inventory_2_outlined,
                color: qty > 0 ? AppColors.brand : AppColors.muted, filled: qty > 0),
            title: i.name,
            subtitle: [
              inr(price),
              if (widget.gst) 'GST ${rateLabel(i.taxRate)}',
              if (i.itemType == 'product') 'Stock ${qtyFmt(stock)} ${i.unit}',
            ].join(' · '),
            // The quantity buttons need the room; the stock is in the line above.
            badge: out && sale && qty == 0 ? const Badge2('Out of stock', color: AppColors.warning) : null,
            onTap: () => _set(i.id, qty + 1),
            trailing: qty == 0
                ? OutlinedButton(onPressed: () => _set(i.id, 1), child: const Text('Add'))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Less',
                        icon: const Icon(Icons.remove, size: 18),
                        onPressed: () => _set(i.id, qty - 1),
                      ),
                      SizedBox(
                        width: 36,
                        child: Text(qtyFmt(qty),
                            textAlign: TextAlign.center,
                            style: context.tt.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular)),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'More',
                        icon: const Icon(Icons.add, size: 18),
                        onPressed: () => _set(i.id, qty + 1),
                      ),
                    ],
                  ),
          );
        }

        void done() => Navigator.pop(context, <LineDraft>[
              for (final e in picked) line(e),
            ]);

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Add items', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.add_box_outlined, size: 18),
                    label: const Text('New item'),
                    onPressed: _newItem,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.sm),
              child: SearchPill(
                hint: 'Search by name, code or HSN',
                controller: _search,
                focusNode: _searchFocus,
                autofocus: true,
                onChanged: (v) => setState(() => _q = v.trim()),
                onSubmitted: (_) => _scanned(s.items),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.lg),
                children: [
                  if (_q.isNotEmpty && !s.items.any((i) => i.name.toLowerCase() == q))
                    ListRow(
                      key: const Key('add-new-item'),
                      leading: const IconBadge(Icons.add_box_outlined, color: AppColors.brand),
                      title: 'Add "$_q" as a new item',
                      subtitle: 'Saved, so you can pick it next time',
                      onTap: _newItem,
                    ),
                  ListRow(
                    leading: const IconBadge(Icons.edit_note, color: AppColors.violet),
                    title: _q.isEmpty ? 'One-off line' : 'Add "$_q" as a one-off line',
                    subtitle: widget.gst ? 'Not saved as an item. Set rate and GST next.' : 'Not saved as an item. Set the rate next.',
                    onTap: () => Navigator.pop(context, [
                      LineDraft(name: _q, unit: 'NOS', taxRate: typedLineTaxRate(gst: widget.gst)),
                    ]),
                  ),
                  if (recent.isNotEmpty) ...[
                    const SectionHeader('Recent', padding: _headerPad),
                    for (final i in recent) row(i),
                  ],
                  if (rest.isNotEmpty) ...[
                    SectionHeader(recent.isEmpty ? 'All items' : 'Everything else', padding: _headerPad),
                    for (final i in rest) row(i),
                  ],
                  if (recent.isEmpty && rest.isEmpty)
                    const EmptyIllustration(
                      icon: Icons.inventory_2_outlined,
                      title: 'No items found',
                      message: 'Add a new item, or use a one-off line.',
                    ),
                ],
              ),
            ),
            StickyActionBar(
              child: Row(
                children: [
                  Expanded(
                    child: picked.isEmpty
                        ? Text('Tap items to add them',
                            style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant))
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${picked.length} ${picked.length == 1 ? 'item' : 'items'}',
                                  style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
                              MoneyText(inr(total), size: 18),
                            ],
                          ),
                  ),
                  FilledButton.icon(
                    onPressed: picked.isEmpty ? null : done,
                    icon: const Icon(Icons.check),
                    label: Text(picked.isEmpty ? 'Add' : 'Add ${picked.length}'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Picks a cash or bank account.
Future<Account?> showAccountPicker(BuildContext context, List<Account> accounts, {int? selectedId}) =>
    showModalBottomSheet<Account>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.lg),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.sm),
              child: Text('Choose account', style: ctx.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            for (final a in accounts)
              ListRow(
                leading: IconBadge(a.kind == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined,
                    color: a.kind == 'cash' ? AppColors.positive : AppColors.sky, filled: a.id == selectedId),
                title: a.name,
                subtitle: a.kind == 'bank' && a.accountNumber.isNotEmpty ? 'A/c ${a.accountNumber}' : null,
                trailing: a.id == selectedId ? const Icon(Icons.check_circle, color: AppColors.brand) : null,
                onTap: () => Navigator.pop(ctx, a),
              ),
          ],
        ),
      ),
    );
