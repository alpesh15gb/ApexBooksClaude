part of 'txn_form_screen.dart';

/// Phone layout of the document form (below [docWideBreakpoint]).
///
/// One column, top to bottom: customer, details, items, summary, payment,
/// more details; Save stays in a bar at the bottom. It reuses all of
/// [_TxnFormState]'s fields and its save, so both layouts save the same
/// document.
extension _PhoneDocForm on _TxnFormState {
  Widget _phoneForm(
    BuildContext context, {
    required BooksSnapshot? snap,
    required List<Item> items,
    required DocTotals totals,
    required double paid,
    required String? badge,
  }) {
    final due = round2(totals.total - paid);
    final count = _realLines.length;
    final caption = !_hasPayment || count == 0
        ? '$count ${count == 1 ? 'item' : 'items'}'
        : due.abs() > 0.009
            ? '${_balanceRow(due).$1} ${inr(_balanceRow(due).$2)}'
            : 'Fully ${type.paidLabel.toLowerCase()}';
    return PhoneFormScaffold(
      title: spec.editId != null ? 'Edit ${formTitle(type).toLowerCase()}' : 'New ${formTitle(type).toLowerCase()}',
      subtitle: badge ?? '$_prefix$_number',
      accent: colorFor(type),
      bottomBar: PhoneActionBar(
        amount: inr(totals.total),
        caption: caption,
        captionColor: _hasPayment && count > 0 && due > 0.009 ? AppColors.negative : null,
        busy: _saving,
        secondary: BarButton('Save and share', () => _save(share: true),
            icon: Icons.share_outlined, key: const Key('save-share')),
        primary: BarButton('Save', () => _save(), key: const Key('save')),
        more: spec.editId == null
            ? [
                SheetAction(Icons.print_outlined, 'Save and print', () => _save(print: true)),
                SheetAction(Icons.add_rounded, 'Save and start a new one', () => _save(andNew: true)),
              ]
            : [SheetAction(Icons.print_outlined, 'Save and print', () => _save(print: true))],
      ),
      children: [
        _unsaved(const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm)),
        if (_returnNote != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
            child: _InfoNote(_returnNote!, key: const Key('return-note')),
          ),
        _phoneParty(context, snap),
        _phoneDetails(context),
        _phoneItems(context, items),
        _phoneSummary(context, totals, paid),
        if (_hasPayment) _phonePayment(context, snap, totals, paid),
        _phoneMore(context),
      ],
    );
  }

  // ------------------------------------------------------------ customer

  Future<void> _phonePickParty() async {
    // A name from an estimate is searched for, ready to add as a customer.
    final pick = await showPartyPicker(context,
        type: type, query: _party == null && !_partyOptional ? _partyText.text.trim() : '');
    if (pick == null || !mounted) return;
    if (pick.name != null) {
      _update(() {
        _party = null;
        _partyText.text = pick.name!;
        _phone.clear();
        _placeOfSupply = _business.stateCode;
      });
      return;
    }
    if (pick.cashSale) {
      _update(() {
        _party = null;
        _partyText.clear();
        _phone.clear();
        _placeOfSupply = _business.stateCode;
        _cash = true;
        _fullyPaid = false;
      });
      return;
    }
    if (pick.partyId == null) return;
    _update(() {
      // A party replaces a cash document; it stays fully paid.
      if (_partyOptional) {
        _cash = false;
        _fullyPaid = true;
      }
    });
    await _usePartyId(pick.partyId!);
  }

  Widget _phoneParty(BuildContext context, BooksSnapshot? snap) {
    final role = type.partyRole;
    final p = _party;
    final toggle = _hasPayment ? CreditCashToggle(cash: _cash, onChanged: _setCash) : null;
    if (p != null) {
      final balance = snap?.partyBalance[p.id];
      final info = [
        if (_gst || p.gstin.isNotEmpty) p.gstin.isNotEmpty ? 'GSTIN ${p.gstin}' : 'Unregistered',
        if (p.phone.isNotEmpty) p.phone,
      ].join(', ');
      final totals = _totals;
      final limit = _limitNote(context, _overLimit(snap, round2(totals.total - _paidFor(totals))));
      return FormSection(title: role, trailing: toggle, children: [
        InkWell(
          key: const Key('pick-party'),
          onTap: _phonePickParty,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, 12, Space.sm, 12),
            child: Row(children: [
              InitialsAvatar(p.name, radius: 20),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.titleSmall?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  if (info.isNotEmpty) Text(info,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                  if (balance != null && balance.abs() > 0.009) BalanceText(balance, showLabel: true, align: CrossAxisAlignment.start),
                  ?limit,
                ]),
              ),
              TextButton(onPressed: _phonePickParty, child: const Text('Change')),
            ]),
          ),
        ),
      ]);
    }
    if (_partyOptional) {
      return FormSection(title: role, trailing: toggle, children: [
        FieldTile(
          key: const Key('pick-party'),
          label: type.cashName,
          value: type.side == TxnSide.sale ? 'Walk-in customer' : 'No supplier account',
          caption: 'Paid in full, no ${role.toLowerCase()} account needed',
          leading: IconBadge(Icons.storefront_rounded, color: AppColors.positive, size: 40),
          trailing: TextButton(onPressed: _phonePickParty, child: const Text('Change')),
          onTap: _phonePickParty,
        ),
        PhoneTextField(
          label: type.side == TxnSide.sale ? 'Billing name (optional)' : 'Supplier name (optional)',
          controller: _partyText,
          fieldKey: const Key('party-field'),
          textCapitalization: TextCapitalization.words,
          onChanged: _partyTyped,
        ),
        PhoneTextField(
          label: 'Phone (optional)',
          controller: _phone,
          fieldKey: const Key('party-phone'),
          keyboardType: TextInputType.phone,
        ),
      ]);
    }
    if (_nameOnly) {
      return FormSection(title: role, trailing: toggle, children: [
        FieldTile(
          key: const Key('pick-party'),
          label: role,
          value: _partyText.text,
          caption: 'Name only, no account',
          leading: IconBadge(Icons.person_outline_rounded, color: AppColors.brand, size: 40),
          trailing: TextButton(onPressed: _phonePickParty, child: const Text('Change')),
          onTap: _phonePickParty,
        ),
        PhoneTextField(
          label: 'Phone (optional)',
          controller: _phone,
          fieldKey: const Key('party-phone'),
          keyboardType: TextInputType.phone,
        ),
      ]);
    }
    return FormSection(title: role, trailing: toggle, children: [
      FieldTile(
        key: const Key('pick-party'),
        label: '$role *',
        placeholder: _partyText.text.trim().isNotEmpty
            ? 'Pick or add ${_partyText.text.trim()}'
            : 'Select ${role.toLowerCase()}${_canBeCash ? ' or ${type.cashName.toLowerCase()}' : ''}',
        leading: IconBadge(Icons.person_add_alt_1_rounded, color: AppColors.brand, size: 40),
        onTap: _phonePickParty,
      ),
    ]);
  }

  // ------------------------------------------------------------ details

  Future<void> _phoneEditNumber() async {
    // The zeros of INV-0012 belong to the number as far as the user can see.
    final base = _basePrefix;
    final typed = await showDialog<(String, int)>(
      context: context,
      builder: (_) => _NumberDialog(
        title: _numberLabel.replaceAll('.', ''),
        prefix: base,
        number: '${_prefix.substring(base.length)}$_number',
      ),
    );
    if (typed == null || !mounted) return;
    _update(() {
      _useNumber(typed);
      _numberTyped = true;
    });
  }

  Future<void> _phonePickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    _update(() {
      final old = _date;
      _date = d;
      if (_dueDate != null) _dueDate = _dueDate!.add(_date.difference(old));
    });
  }

  Future<void> _phonePickDue() async {
    final days = _dueDate?.difference(_date).inDays;
    final estimate = type == TxnType.estimate;
    final choice = await showChoiceSheet<int>(
      context,
      title: estimate ? 'Valid till' : 'Due date',
      selected: days == null ? -1 : (const [0, 7, 15, 30, 45].contains(days) ? days : -2),
      options: [
        const ChoiceOption(-1, 'No due date'),
        if (!estimate) const ChoiceOption(0, 'Due on receipt'),
        for (final n in const [7, 15, 30, 45])
          ChoiceOption(n, estimate ? '$n days' : 'Net $n', subtitle: dateFmt(_date.add(Duration(days: n)))),
        const ChoiceOption(-2, 'Pick a date', icon: Icons.event_rounded),
      ],
    );
    if (choice == null || !mounted) return;
    if (choice == -1) return _update(() => _dueDate = null);
    if (choice >= 0) return _update(() => _dueDate = _date.add(Duration(days: choice)));
    final d = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? _date.add(const Duration(days: 15)),
      firstDate: _date,
      lastDate: DateTime(2100),
    );
    if (d != null && mounted) _update(() => _dueDate = d);
  }

  Widget _phoneDetails(BuildContext context) {
    final state = stateName(_placeOfSupply);
    final dueDays = _dueDate?.difference(_date).inDays;
    final due = !_hasDueDate
        ? null
        : FieldTile(
            key: const Key('due-date'),
            label: type == TxnType.estimate ? 'Valid till' : 'Due date',
            value: _dueDate == null ? null : dateFmt(_dueDate!),
            placeholder: 'None',
            caption: dueDays == null
                ? null
                : dueDays <= 0
                    ? 'Due on receipt'
                    : 'In $dueDays ${dueDays == 1 ? 'day' : 'days'}',
            onTap: _phonePickDue,
          );
    final supply = !_gst
        ? null
        : FieldTile(
            key: const Key('place-of-supply'),
            label: 'Place of supply',
            value: state.isEmpty ? null : state,
            caption: state.isEmpty ? null : (_inter ? 'IGST applies' : 'CGST + SGST apply'),
            onTap: () async {
              final s = await pickState(context, current: _placeOfSupply);
              if (s != null) _update(() => _placeOfSupply = s.code);
            },
          );
    return FormSection(title: 'Details', children: [
      Row(children: [
        Expanded(
          child: FieldTile(
            key: const Key('doc-number'),
            label: _numberLabel.replaceAll('.', ''),
            value: '$_prefix$_number',
            icon: Icons.edit_outlined,
            onTap: _phoneEditNumber,
          ),
        ),
        Expanded(
          child: FieldTile(
            key: const Key('doc-date'),
            label: 'Date',
            value: dateFmt(_date),
            icon: Icons.calendar_today_outlined,
            onTap: _phonePickDate,
          ),
        ),
      ]),
      // Side by side, so the items come into view sooner.
      if (due != null && supply != null)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: due), Expanded(child: supply)])
      else
        ?(due ?? supply),
      // A customer's order number is rarely needed, so for sales it waits
      // under More details and the items come into view sooner.
      if (type.side == TxnSide.purchase)
        PhoneTextField(
          label: _refLabel.replaceAll('.', ''),
          hint: 'Optional',
          controller: _refNo,
          fieldKey: const Key('ref-no'),
        ),
    ]);
  }

  // ------------------------------------------------------------ items

  Future<void> _phoneAddItems(List<Item> items) async {
    final picked = await showItemPicker(context, type: type, gst: _gst);
    if (picked == null || picked.isEmpty || !mounted) return;
    if (picked.length == 1 && picked.first.itemId == null) return _phoneAddCustom(picked.first);
    _update(() {
      _lines.removeWhere((l) => l.isBlank);
      for (final p in picked) {
        if (p.itemId != null) {
          final item = items.where((i) => i.id == p.itemId).firstOrNull;
          if (item != null) p.applyItem(item, salePrice: type.usesSalePrice, includesTax: _priceIncl, taxed: _gst);
        }
        p.priceIncludesTax = _priceIncl;
        final same =
            p.itemId == null ? null : _lines.where((x) => x.itemId == p.itemId && x.rate == p.rate && x.unit == p.unit).firstOrNull;
        if (same != null) {
          same.qty += p.qty;
        } else {
          _lines.add(p);
        }
      }
    });
  }

  /// Fills in a line that isn't one of the items. It joins the bill only
  /// when the editor is closed with Done.
  Future<void> _phoneAddCustom([LineDraft? started]) async {
    final line = started ?? LineDraft(name: '', taxRate: typedLineTaxRate(gst: _gst));
    line.priceIncludesTax = _priceIncl;
    final res = await showLineEditor(context, line,
        interState: _inter, gst: _gst, isNew: true, canAddAnother: true);
    if (res?.line == null || res!.deleted || !mounted) return;
    _update(() {
      _lines.removeWhere((l) => l.isBlank);
      _lines.add(res.line!);
    });
    if (res.another) await _phoneAddCustom();
  }

  Future<void> _phoneEditLine(LineDraft line) async {
    final res = await showLineEditor(context, line,
        interState: _inter,
        gst: _gst,
        pastRates: line.itemId == null || _party == null
            ? null
            : lastRates(ref.read(databaseProvider),
                itemId: line.itemId!, partyId: _party!.id, side: type.side));
    if (res == null || !mounted) return;
    final i = _lines.indexOf(line);
    if (i < 0) return;
    _update(() {
      if (res.deleted) {
        _lines.removeAt(i);
      } else if (res.line != null) {
        _lines[i] = res.line!;
      }
    });
  }

  void _phoneRemoveLine(LineDraft l) {
    final i = _lines.indexOf(l);
    _update(() => _lines.remove(l));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed ${l.name}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (mounted) _update(() => _lines.insert(i.clamp(0, _lines.length), l));
          },
        ),
      ));
  }

  Widget _phoneItems(BuildContext context, List<Item> items) {
    final lines = _realLines;
    var qty = 0.0;
    for (final l in lines) {
      qty += l.qty;
    }
    final accent = context.cs.primary;
    return FormSection(
      title: 'Items',
      trailing: !_gst ? null : TextButton.icon(
        key: const Key('price-mode'),
        onPressed: () async {
          final v = await showChoiceSheet<bool>(context,
              title: 'Item prices',
              selected: _priceIncl,
              options: const [
                ChoiceOption(false, 'Prices without GST', subtitle: 'GST is added on top'),
                ChoiceOption(true, 'Prices include GST', subtitle: 'GST is taken out of the price'),
              ]);
          if (v != null) _setPriceMode(v);
        },
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
        label: Text(_priceIncl ? 'With GST' : 'Without GST'),
      ),
      children: [
        if (lines.isNotEmpty)
          PhoneLines(
            lines: lines,
            interState: _inter,
            gst: _gst,
            onTap: _phoneEditLine,
            onQty: (l, q) => _update(() => l.qty = q),
            onRemove: _phoneRemoveLine,
            onMove: (from, to) => _update(() => moveLine(_lines, _lines.indexOf(lines[from]), _lines.indexOf(lines[to]))),
          ),
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, Space.lg, kPhonePad, Space.sm),
            child: Text(switch (type) {
              TxnType.purchaseBill => 'No items yet. Add what you bought.',
              TxnType.purchaseOrder => 'No items yet. Add what you are ordering.',
              TxnType.purchaseReturn => 'No items yet. Add what you are returning.',
              _ => 'No items yet. Add what you are billing.',
            },
                style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.sm, Space.xs, Space.sm, Space.xs),
          child: Row(children: [
            Expanded(
              child: TextButton.icon(
                key: const Key('add-items'),
                onPressed: () => _phoneAddItems(items),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, kTapTarget),
                  alignment: Alignment.centerLeft,
                  textStyle: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                icon: Icon(Icons.add_circle_rounded, color: accent),
                label: const Text('Add item'),
              ),
            ),
            TextButton(
              key: const Key('add-custom-line'),
              onPressed: () => _phoneAddCustom(),
              style: TextButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
              child: const Text('New line'),
            ),
          ]),
        ),
        if (lines.isNotEmpty)
          AmountLine(
            '${lines.length} ${lines.length == 1 ? 'item' : 'items'}, Qty ${qtyFmt(qty)}',
            inr(round2(lines.fold(0.0, (s, l) => s + l.calc(_inter).total))),
          ),
      ],
    );
  }

  // ------------------------------------------------------------ summary

  Widget _phoneSummary(BuildContext context, DocTotals totals, double paid) {
    final due = round2(totals.total - paid);
    return FormSection(title: 'Summary', dividers: false, children: [
      const SizedBox(height: Space.xs),
      for (final (label, value) in _summaryRows(totals)) AmountLine(label, value),
      AmountLine(
        'Discount on the bill',
        '',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          _discountUnit(context),
          const SizedBox(width: Space.sm),
          SizedBox(
            width: 72,
            child: TextField(
              key: const Key('bill-discount'),
              controller: _billDisc,
              textAlign: TextAlign.right,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: amountFormatters,
              style: context.tt.bodyMedium?.copyWith(fontFeatures: tabular, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(
                  hintText: '0', isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 8)),
              onChanged: (_) => _update(() {}),
            ),
          ),
        ]),
      ),
      if (_billDiscountNote != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.xs),
          child: Text(_billDiscountNote!,
              style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
        ),
      AmountLine(
        'Additional charges',
        '',
        trailing: SizedBox(
          width: 120,
          child: TextField(
            key: const Key('charges'),
            controller: _charges,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountFormatters,
            style: context.tt.bodyMedium?.copyWith(fontFeatures: tabular, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(
                hintText: '0', isDense: true, prefixText: '₹ ', contentPadding: EdgeInsets.symmetric(vertical: 8)),
            onChanged: (_) => _update(() {}),
          ),
        ),
      ),
      if (_gst && parseAmount(_charges.text) > 0)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const Key('charges-gst'),
            onPressed: _chargesToLine,
            style: TextButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
            child: const Text('Charge GST on this'),
          ),
        ),
      SwitchTile(
        title: 'Round off',
        subtitle: totals.roundOff == 0 ? null : '${totals.roundOff > 0 ? '+' : ''}${numInput(totals.roundOff)}',
        value: _roundOff,
        switchKey: const Key('round-off'),
        onChanged: (v) => _update(() => _roundOff = v),
      ),
      Divider(height: 1, indent: kPhonePad, endIndent: kPhonePad, color: context.line),
      AmountLine('Total', inr(totals.total), strong: true),
      if (_hasPayment && paid > 0)
        AmountLine(due < -0.009 ? _balanceRow(due).$1 : 'Balance due', inr(_balanceRow(due).$2), color: due > 0.009 ? AppColors.negative : AppColors.positive),
    ]);
  }

  // ------------------------------------------------------------ payment

  Widget _phonePayment(BuildContext context, BooksSnapshot? snap, DocTotals totals, double paid) {
    final accounts = snap?.accounts ?? const <Account>[];
    final account = accounts.where((a) => a.id == _accountId).firstOrNull ?? accounts.firstOrNull;
    final on = _cash || _fullyPaid || parseAmount(_paid.text) > 0 || _phonePaidOpen;
    final verb = type.paidLabel.toLowerCase();
    return FormSection(title: 'Payment', children: [
      SwitchTile(
        title: 'Payment $verb',
        subtitle: _partyOptional
            ? '${type.cashName}s are paid in full'
            : on
                ? null
                : 'Turn on if the ${type.partyRole.toLowerCase()} has paid now',
        value: on,
        switchKey: const Key('paid-switch'),
        onChanged: _partyOptional
            ? null
            : (v) => _update(() {
                  _cash = false;
                  _phonePaidOpen = v;
                  _fullyPaid = v;
                  _paid.text = v ? numInput(totals.total) : '';
                }),
      ),
      if (on) ...[
        if (_cash || _fullyPaid)
          FieldTile(
            key: const Key('paid-full'),
            label: 'Amount $verb',
            value: inr(paid),
            caption: 'Full amount',
            trailing: _cash
                ? null
                : TextButton(
                    onPressed: () => _update(() {
                      _fullyPaid = false;
                      _phonePaidOpen = true;
                      _paid.text = numInput(totals.total);
                    }),
                    child: const Text('Part payment'),
                  ),
            icon: null,
          )
        else
          PhoneTextField(
            label: 'Amount $verb',
            controller: _paid,
            fieldKey: const Key('paid-amount'),
            prefixText: '₹ ',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountFormatters,
            onChanged: (_) => _update(() {}),
            suffix: TextButton(
              onPressed: () => _update(() => _fullyPaid = true),
              child: const Text('Full amount'),
            ),
          ),
        if (accounts.isNotEmpty)
          FieldTile(
            key: const Key('payment-account'),
            label: type.accountLabel,
            value: account == null ? null : '${account.name}${account.kind == 'cash' ? '' : ', $_mode'}',
            onTap: () async {
              final id = await showChoiceSheet<int>(context,
                  title: type.accountLabel,
                  selected: account?.id,
                  options: [
                    for (final a in accounts)
                      ChoiceOption(a.id, a.name,
                          icon: a.kind == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined),
                  ]);
              if (id == null || !context.mounted) return;
              final a = accounts.firstWhere((a) => a.id == id);
              String mode = a.kind == 'cash' ? 'Cash' : (_mode == 'Cash' ? 'UPI' : _mode);
              if (a.kind != 'cash' && context.mounted) {
                final m = await showChoiceSheet<String>(context,
                    title: 'How was it paid?',
                    selected: mode,
                    options: [for (final m in paymentModes) if (m != 'Cash') ChoiceOption(m, m)]);
                if (m != null) mode = m;
              }
              _update(() {
                _accountId = id;
                _mode = mode;
              });
            },
          ),
      ],
    ]);
  }

  // ------------------------------------------------------------ more

  Widget _phoneMore(BuildContext context) {
    final kept = _oldFiles.where((f) => !_dropFiles.contains(f)).toList();
    Widget add(String label, IconData icon, VoidCallback onTap, {Key? key}) => ListTile(
          key: key,
          minTileHeight: kTapTarget + 4,
          leading: Icon(icon, color: context.cs.primary),
          title: Text(label, style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w600)),
          onTap: onTap,
        );
    return FormSection(title: 'More details', children: [
      if (type != TxnType.estimate && type.side != TxnSide.purchase)
        PhoneTextField(
          label: _refLabel.replaceAll('.', ''),
          hint: 'Optional',
          controller: _refNo,
          fieldKey: const Key('ref-no'),
        ),
      if (hasTransport(type))
        if (_showTransport) ...[
          PhoneTextField(
            label: 'Vehicle number',
            controller: _vehicle,
            fieldKey: const Key('vehicle'),
            textCapitalization: TextCapitalization.characters,
          ),
          PhoneTextField(
            label: 'Transporter',
            controller: _transporter,
            fieldKey: const Key('transporter'),
            textCapitalization: TextCapitalization.words,
          ),
        ] else
          add('Add vehicle and transporter', Icons.local_shipping_outlined,
              () => _update(() => _showTransport = true),
              key: const Key('add-transport')),
      if (_showNotes)
        PhoneTextField(
          label: 'Note for the ${type.partyRole.toLowerCase()} (printed)',
          controller: _notes,
          fieldKey: const Key('doc-notes'),
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
        )
      else
        add('Add a note', Icons.notes_rounded, () => _update(() => _showNotes = true), key: const Key('add-note')),
      if (_showTerms)
        PhoneTextField(
          label: 'Terms and conditions',
          controller: _terms,
          minLines: 2,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
        )
      else
        add('Add terms and conditions', Icons.format_list_bulleted_rounded, () => _update(() => _showTerms = true)),
      if (BillAttachments.supported) ...[
        add('Attach a photo', Icons.add_a_photo_outlined, () => _pickFiles(images: true)),
        add('Attach a file', Icons.attach_file_rounded, () => _pickFiles(images: false)),
        const DeviceOnlyNote(),
      ],
      if (_newFiles.isNotEmpty || kept.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, Space.md),
          child: Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
            for (final f in kept)
              InputChip(
                avatar: Icon(BillAttachments.isImage(f) ? Icons.image_outlined : Icons.picture_as_pdf_outlined,
                    size: 18),
                label: Text(BillAttachments.displayName(f)),
                onDeleted: () => _update(() => _dropFiles.add(f)),
              ),
            for (final f in _newFiles)
              InputChip(
                avatar: Icon(
                    f.name.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
                    size: 18),
                label: Text(f.name),
                onDeleted: () => _update(() => _newFiles.remove(f)),
              ),
          ]),
        ),
    ]);
  }
}

/// Prefix and number of a document in two boxes. Zeros typed before the
/// number come back at the end of the prefix.
class _NumberDialog extends StatefulWidget {
  const _NumberDialog({required this.title, required this.prefix, required this.number});
  final String title;
  final String prefix;
  final String number;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _prefix = TextEditingController(text: widget.prefix);
  late final _number = TextEditingController(text: widget.number);

  @override
  void dispose() {
    _prefix.dispose();
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final digits = _number.text;
    final n = int.tryParse(digits) ?? 0;
    return AlertDialog(
      title: Text(widget.title),
      content: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
            controller: _prefix,
            decoration: const InputDecoration(labelText: 'Prefix'),
          ),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: TextField(
            key: const Key('doc-number-phone'),
            controller: _number,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Number',
              errorText: n > 0 ? null : 'Enter a number above 0',
              errorMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: n <= 0
              ? null
              : () => Navigator.pop(
                  context, ('${_prefix.text.trim()}${digits.substring(0, digits.length - '$n'.length)}', n)),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
