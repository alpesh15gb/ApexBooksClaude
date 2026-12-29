import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../data/db.dart';
import '../../../data/providers.dart';
import '../../../data/txn_type.dart';
import '../../../ui/ui.dart';
import '../../nav.dart';
import '../../parties/party_form_screen.dart';
import 'doc_frame.dart';

sealed class _POpt {}

class _PartyOpt extends _POpt {
  _PartyOpt(this.party);
  final Party party;
}

class _QuickAddOpt extends _POpt {
  _QuickAddOpt(this.name);
  final String name;
}

class _FullFormOpt extends _POpt {
  _FullFormOpt(this.name);
  final String name;
}

/// Type-ahead party box for the top left of a document: search by name,
/// phone or GSTIN, see each party's balance, or add a new party in one
/// step without leaving the form.
class PartyField extends ConsumerStatefulWidget {
  const PartyField({
    super.key,
    required this.label,
    required this.controller,
    required this.parties,
    required this.balances,
    required this.side,
    required this.selected,
    required this.onTyped,
    required this.onPicked,
    required this.onAdded,
    this.onDone,
    this.optional = false,
    this.autofocus = false,
  });

  /// The party is settled, so the cursor can go to the items.
  final VoidCallback? onDone;

  /// Enter on an empty box goes on without a party.
  final bool optional;
  final bool autofocus;

  final String label;
  final TextEditingController controller;

  /// Parties to offer, most relevant first.
  final List<Party> parties;
  final Map<int, double> balances;
  final TxnSide side;
  final Party? selected;
  final ValueChanged<String> onTyped;
  final ValueChanged<Party> onPicked;
  final ValueChanged<int> onAdded;

  @override
  ConsumerState<PartyField> createState() => _PartyFieldState();
}

class _PartyFieldState extends ConsumerState<PartyField> {
  final _focus = FocusNode();

  bool get _supplier => widget.side == TxnSide.purchase;
  String get _role => _supplier ? 'supplier' : 'customer';

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  bool _fits(Party p) {
    if (widget.side == TxnSide.sale && p.partyType == 'supplier') return false;
    if (widget.side == TxnSide.purchase && p.partyType == 'customer') return false;
    return true;
  }

  Iterable<_POpt> _options(String text) {
    final q = text.trim().toLowerCase();
    final fitting = widget.parties.where(_fits);
    final matches = q.isEmpty
        ? fitting.take(8)
        : fitting
            .where((p) =>
                p.name.toLowerCase().contains(q) ||
                (p.phone.isNotEmpty && p.phone.contains(q)) ||
                (p.gstin.isNotEmpty && p.gstin.toLowerCase().contains(q)))
            .take(12);
    final exact = widget.parties.any((p) => p.name.toLowerCase() == q);
    return [
      for (final p in matches) _PartyOpt(p),
      if (q.isNotEmpty && !exact) _QuickAddOpt(text.trim()),
      _FullFormOpt(text.trim()),
    ];
  }

  Future<void> _quickAdd(String name) async {
    final business = await ref.read(businessProvider.future);
    final id = await ref.read(partyRepoProvider).save(PartiesCompanion.insert(
          name: name,
          partyType: Value(_role),
          stateCode: Value(business.stateCode),
        ));
    if (!mounted) return;
    widget.onAdded(id);
    widget.onDone?.call();
  }

  Future<void> _fullForm(String name) async {
    final id = await push<int>(
        context, PartyFormScreen(initialName: name.isEmpty ? null : name, defaultType: _role, picking: true));
    if (id == null || !mounted) return;
    widget.onAdded(id);
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<_POpt>(
      textEditingController: widget.controller,
      focusNode: _focus,
      displayStringForOption: (o) => switch (o) {
        _PartyOpt(:final party) => party.name,
        _QuickAddOpt(:final name) => name,
        _FullFormOpt(:final name) => name,
      },
      optionsBuilder: (v) => _options(v.text),
      onSelected: (o) {
        switch (o) {
          case _PartyOpt(:final party):
            widget.onPicked(party);
            widget.onDone?.call();
          case _QuickAddOpt(:final name):
            _quickAdd(name);
          case _FullFormOpt(:final name):
            _fullForm(name);
        }
      },
      fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
        key: const Key('party-field'),
        controller: controller,
        focusNode: focusNode,
        textInputAction: TextInputAction.next,
        style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
        decoration: boxDecoration(
          context,
          widget.label,
          hint: 'Search by name or phone',
          suffix: widget.selected != null
              ? Icon(Icons.check_circle_rounded, color: AppColors.positive, size: 20)
              : const Icon(Icons.search_rounded, size: 20),
        ),
        onTap: widget.selected == null ? () => reopenSuggestions(focusNode) : null,
        onChanged: widget.onTyped,
        // Enter without a change keeps the party that is there.
        onSubmitted: (v) => widget.selected != null || (widget.optional && v.trim().isEmpty)
            ? widget.onDone?.call()
            : onSubmit(),
      ),
      optionsViewBuilder: (context, onSelect, options) {
        final list = options.toList();
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            color: context.panel,
            borderRadius: BorderRadius.circular(Radii.md),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340, maxWidth: 420),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                shrinkWrap: true,
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final o = list[i];
                  final highlighted = AutocompleteHighlightedOption.of(context) == i;
                  final Widget row = switch (o) {
                    _PartyOpt(:final party) => _PartyRow(party: party, balance: widget.balances[party.id]),
                    _QuickAddOpt(:final name) => _ActionRow(
                        icon: Icons.person_add_alt_1_rounded,
                        text: 'Add "$name" as a new $_role',
                      ),
                    _FullFormOpt(:final name) => _ActionRow(
                        icon: Icons.edit_note_rounded,
                        text: name.isEmpty ? 'Add new $_role with details' : 'Add with full details',
                      ),
                  };
                  return InkWell(
                    onTap: () => onSelect(o),
                    child: Container(
                      color: highlighted ? context.cs.primary.withValues(alpha: 0.08) : null,
                      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
                      child: row,
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PartyRow extends StatelessWidget {
  const _PartyRow({required this.party, required this.balance});
  final Party party;
  final double? balance;

  @override
  Widget build(BuildContext context) {
    final b = balance ?? 0;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(party.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              if (party.phone.isNotEmpty)
                Text(party.phone, style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
            ],
          ),
        ),
        if (b.abs() > 0.009)
          Text(inr(b.abs()),
              style: context.tt.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                  color: b > 0 ? AppColors.positive : AppColors.negative)),
      ],
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, size: 20, color: context.cs.primary),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(text,
                style: context.tt.bodyMedium?.copyWith(color: context.cs.primary, fontWeight: FontWeight.w600)),
          ),
        ],
      );
}
