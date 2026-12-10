import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'party_detail_screen.dart';
import 'party_form_screen.dart';

enum PartyFilter { all, customers, suppliers, toCollect, toPay }

class PartyListScreen extends ConsumerStatefulWidget {
  const PartyListScreen({super.key, this.filter = PartyFilter.all});
  final PartyFilter filter;

  @override
  ConsumerState<PartyListScreen> createState() => _PartyListScreenState();
}

class _PartyListScreenState extends ConsumerState<PartyListScreen> {
  late PartyFilter _filter = widget.filter;
  String _q = '';

  String _label(PartyFilter f) => switch (f) {
        PartyFilter.all => 'All',
        PartyFilter.customers => 'Customers',
        PartyFilter.suppliers => 'Suppliers',
        PartyFilter.toCollect => 'To collect',
        PartyFilter.toPay => 'To pay',
      };

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final isRoot = !Navigator.of(context).canPop();
    return Scaffold(
      appBar: AppBar(title: const Text('Parties'), automaticallyImplyLeading: !isRoot),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-party',
        onPressed: () => push(context, const PartyFormScreen()),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Add Party'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final q = _q.toLowerCase();
          final list = s.parties.where((p) {
            final bal = s.partyBalance[p.id] ?? 0;
            final ok = switch (_filter) {
              PartyFilter.all => true,
              PartyFilter.customers => p.partyType != 'supplier',
              PartyFilter.suppliers => p.partyType != 'customer',
              PartyFilter.toCollect => bal > 0.009,
              PartyFilter.toPay => bal < -0.009,
            };
            if (!ok) return false;
            return q.isEmpty ||
                p.name.toLowerCase().contains(q) ||
                p.phone.contains(q) ||
                p.gstin.toLowerCase().contains(q);
          }).toList();
          final collect = s.summary.toCollect;
          final pay = s.summary.toPay;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: _Total(label: 'To collect', value: collect, color: AppColors.positive),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Total(label: 'To pay', value: pay, color: AppColors.negative),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SearchBox(
                    hint: 'Search name, phone or GSTIN',
                    onChanged: (v) => setState(() => _q = v.trim())),
              ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final f in PartyFilter.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text(_label(f)),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? EmptyState(
                        icon: Icons.people_outline,
                        title: s.parties.isEmpty ? 'Add your first party' : 'No parties match',
                        message: s.parties.isEmpty
                            ? 'Customers and suppliers you add here can be picked on invoices and bills.'
                            : null,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                        itemBuilder: (_, i) {
                          final p = list[i];
                          final bal = s.partyBalance[p.id] ?? 0;
                          return ListTile(
                            leading: InitialsAvatar(p.name),
                            title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text([
                              if (p.phone.isNotEmpty) p.phone,
                              if (p.gstin.isNotEmpty) p.gstin,
                              if (p.phone.isEmpty && p.gstin.isEmpty)
                                p.partyType == 'supplier' ? 'Supplier' : 'Customer',
                            ].join(' · ')),
                            trailing: BalanceText(bal, showLabel: true),
                            onTap: () => push(context, PartyDetailScreen(partyId: p.id)),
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

class _Total extends StatelessWidget {
  const _Total({required this.label, required this.value, required this.color});
  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(inr(value), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ],
        ),
      );
}
