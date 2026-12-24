part of 'expense_form_screen.dart';

/// Phone layout of the expense and other income form (below 840 px).
///
/// One column: what it was for (category, amount, date, paid to), GST,
/// payment (paid from, mode), optional lines, then a note and the bill.
/// A single amount covers most expenses; "Split into lines" turns the
/// amount into lines edited with the line sheet. Save stays at the bottom.
extension _PhoneExpenseForm on _ExpenseFormScreenState {
  Widget _phoneForm(BuildContext context, BooksSnapshot s, List<String> categories) {
    final totals = _totals;
    final cat = _category.text.trim();
    final noun = isExpense ? 'expense' : 'income';
    return PhoneFormScaffold(
      title: widget.editId != null ? 'Edit $noun' : 'New $noun',
      subtitle: _number == 0 ? null : '$_prefix$_number',
      accent: colorFor(type),
      confirmClose: () => _dirty,
      bottomBar: PhoneActionBar(
        amount: inr(totals.total),
        caption: cat.isEmpty ? 'Pick a category' : cat,
        busy: _saving,
        primary: BarButton('Save', () => _save(), key: const Key('save')),
        more: widget.editId == null
            ? [SheetAction(Icons.add_rounded, 'Save and start a new one', () => _save(andNew: true))]
            : null,
      ),
      children: [
        _phoneMain(context, s, categories),
        if (_itemized) _phoneLines(context) else _phoneGstSection(context, s, totals),
        if (_itemized) _phoneTotals(context, s, totals),
        _phonePayment(context, s),
        _phoneMoreSection(context),
      ],
    );
  }

  // ------------------------------------------------------------ main

  Future<void> _phonePickCategory(List<String> categories) async {
    final current = _category.text.trim();
    final pick = await showChoiceSheet<String>(
      context,
      title: isExpense ? 'Expense category' : 'Income category',
      selected: current,
      options: [
        const ChoiceOption('', 'New category', icon: Icons.add_rounded),
        for (final c in categories) ChoiceOption(c, c),
      ],
    );
    if (pick == null || !mounted) return;
    if (pick.isNotEmpty) return _touch(() => _category.text = pick);
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New category'),
        content: TextField(
          key: const Key('new-category'),
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'For example, Office supplies'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Add')),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.trim().isNotEmpty && mounted) _touch(() => _category.text = name.trim());
  }

  Future<void> _phonePickParty(BooksSnapshot s) async {
    // The picker's wording follows the type it is given: suppliers for
    // expenses, customers for income.
    final pick = await showPartyPicker(context, type: isExpense ? TxnType.purchaseBill : TxnType.estimate);
    if (pick?.partyId == null || !mounted) return;
    await _usePartyId(pick!.partyId!);
  }

  Widget _phoneMain(BuildContext context, BooksSnapshot s, List<String> categories) {
    final cat = _category.text.trim();
    final quick = recentCategories(
        s.txns, type, isExpense ? defaultExpenseCategories : defaultIncomeCategories,
        limit: 6);
    final party = _partyId == null ? null : s.partyById[_partyId];
    final name = _party.text.trim();
    return FormSection(title: isExpense ? 'Expense' : 'Income', children: [
      FieldTile(
        key: const Key('expense-category'),
        label: 'Category *',
        value: cat.isEmpty ? null : cat,
        placeholder: 'Select category',
        onTap: () => _phonePickCategory(categories),
      ),
      if (cat.isEmpty && quick.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.md),
          child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
            for (final q in quick)
              ActionPill(
                label: q,
                onPressed: () => _touch(() => _category.text = q),
              ),
          ]),
        ),
      if (!_itemized)
        PhoneTextField(
          label: isExpense ? (_unpaid ? 'Amount owed' : 'Amount paid') : 'Amount received',
          controller: _amount,
          fieldKey: const Key('expense-amount'),
          prefixText: '₹ ',
          hint: '0',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: amountFormatters,
          onChanged: (_) => _touch(() {}),
        ),
      FieldTile(
        key: const Key('expense-date'),
        label: 'Date',
        value: dateFmt(_date),
        icon: Icons.calendar_today_outlined,
        onTap: () async {
          final d = await showDatePicker(
            context: context,
            initialDate: _date,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          );
          if (d != null && mounted) _touch(() => _date = dateOnly(d));
        },
      ),
      FieldTile(
        key: const Key('expense-party'),
        label: isExpense ? (_unpaid ? 'Owed to *' : 'Paid to') : 'Received from',
        value: name.isEmpty ? null : name,
        placeholder: _unpaid ? 'Pick who you owe' : 'Optional',
        caption: party != null && party.gstin.isNotEmpty ? 'GSTIN ${party.gstin}' : null,
        onTap: () => _phonePickParty(s),
        trailing: name.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => _touch(() {
                  _party.clear();
                  _partyId = null;
                }),
              ),
      ),
      if (isExpense)
        PhoneTextField(
          label: 'Supplier bill number',
          controller: _refNo,
          fieldKey: const Key('expense-ref-no'),
          hint: 'Optional',
          onChanged: (_) => _touch(() {}),
        ),
      if (_showIncomeHint)
        Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, Space.md),
          child: Text(_ExpenseFormScreenState._incomeHint,
              style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
        ),
    ]);
  }

  // ------------------------------------------------------------ GST

  Future<void> _phonePickTaxType() async {
    final v = await showChoiceSheet<bool>(context,
        title: 'Tax type',
        selected: _interState,
        options: const [
          ChoiceOption(false, 'CGST + SGST', subtitle: 'Paid within your state'),
          ChoiceOption(true, 'IGST', subtitle: 'Paid to someone in another state'),
        ]);
    if (v != null && mounted) _touch(() => _interState = v);
  }

  Widget _taxTypeTile() => FieldTile(
        key: const Key('tax-type'),
        label: 'Tax type',
        value: _interState ? 'IGST' : 'CGST + SGST',
        onTap: _phonePickTaxType,
      );

  Widget _phoneGstSection(BuildContext context, BooksSnapshot s, DocTotals totals) {
    return FormSection(title: _gst ? 'GST' : 'Lines', children: [
      if (_gst)
      FieldTile(
        key: const Key('expense-gst'),
        label: 'GST in this amount',
        value: _simpleGst <= 0 ? 'No GST' : 'GST ${numInput(_simpleGst)}%',
        caption: _gstNote(s, totals),
        onTap: () async {
          final v = await showChoiceSheet<double>(context,
              title: 'GST in this amount',
              selected: _simpleGst,
              options: [
                for (final r in gstRates) ChoiceOption(r, r == 0 ? 'No GST' : 'GST ${numInput(r)}%'),
              ]);
          if (v != null && mounted) _touch(() => _simpleGst = v);
        },
      ),
      if (_simpleGst > 0) ...[
        _taxTypeTile(),
        AmountLine('Before GST', inr(totals.taxable)),
        if (_interState)
          AmountLine('IGST', inr(totals.igst))
        else ...[
          AmountLine('CGST', inr(totals.cgst)),
          AmountLine('SGST', inr(totals.sgst)),
        ],
      ],
      ListTile(
        key: const Key('split-lines'),
        minTileHeight: kTapTarget + 4,
        leading: Icon(Icons.format_list_bulleted_rounded, color: context.cs.primary),
        title: Text('Split into lines',
            style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w600)),
        subtitle: Text(_gst ? 'For a bill with several things at different GST rates' : 'For a bill with several things on it'),
        onTap: () {
          _splitIntoLines();
          if (_lines.isEmpty) _phoneAddLine();
        },
      ),
    ]);
  }

  // ------------------------------------------------------------ lines

  Future<void> _phoneAddLine() async {
    final res = await showLineEditor(context, LineDraft(name: '', priceIncludesTax: _priceIncl),
        interState: _interState, gst: _gst);
    if (res?.line == null || res!.deleted || !mounted) return;
    _touch(() {
      _lines.removeWhere((l) => l.isBlank);
      _lines.add(res.line!);
    });
  }

  Future<void> _phoneEditLine(LineDraft line) async {
    final res = await showLineEditor(context, line, interState: _interState, gst: _gst);
    if (res == null || !mounted) return;
    final i = _lines.indexOf(line);
    if (i < 0) return;
    _touch(() {
      if (res.deleted) {
        _lines.removeAt(i);
      } else if (res.line != null) {
        _lines[i] = res.line!;
      }
    });
  }

  Widget _phoneLines(BuildContext context) {
    final lines = _realLines;
    return FormSection(
      title: 'Lines',
      trailing: !_gst ? null : TextButton.icon(
        key: const Key('price-mode'),
        onPressed: () async {
          final v = await showChoiceSheet<bool>(context,
              title: 'Prices',
              selected: _priceIncl,
              options: const [
                ChoiceOption(true, 'Prices include GST', subtitle: 'GST is taken out of the price'),
                ChoiceOption(false, 'Prices without GST', subtitle: 'GST is added on top'),
              ]);
          if (v != null) {
            _setPriceMode(v);
                  }
        },
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
        label: Text(_priceIncl ? 'With GST' : 'Without GST'),
      ),
      children: [
        PhoneLines(
          lines: lines,
          interState: _interState,
          gst: _gst,
          onTap: _phoneEditLine,
          onQty: (l, q) => _touch(() => l.qty = q),
          onRemove: (l) => _touch(() => _lines.remove(l)),
          onMove: (from, to) => _touch(() {
            _lines.removeWhere((l) => l.isBlank);
            moveLine(_lines, from, to);
          }),
        ),
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, Space.lg, kPhonePad, Space.sm),
            child: Text('No lines yet. Add what you paid for.',
                style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('add-line'),
              onPressed: _phoneAddLine,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, kTapTarget),
                textStyle: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              icon: Icon(Icons.add_circle_rounded, color: context.cs.primary),
              label: const Text('New line'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _phoneTotals(BuildContext context, BooksSnapshot s, DocTotals totals) {
    final tax = totals.cgst + totals.sgst + totals.igst;
    return FormSection(title: 'Summary', dividers: false, children: [
      const SizedBox(height: Space.xs),
      if (_gst) AmountLine('Before GST', inr(totals.taxable)),
      if (totals.discount > 0) AmountLine('Discount', '− ${inr(totals.discount)}'),
      if (tax > 0) ...[
        if (_interState)
          AmountLine('IGST', inr(totals.igst))
        else ...[
          AmountLine('CGST', inr(totals.cgst)),
          AmountLine('SGST', inr(totals.sgst)),
        ],
      ],
      if (tax > 0) _taxTypeTile(),
      Divider(height: 1, indent: kPhonePad, endIndent: kPhonePad, color: context.line),
      AmountLine('Total', inr(totals.total), strong: true),
      if (_gstNote(s, totals) case final note?)
        Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
          child: Text(note, style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
        ),
    ]);
  }

  // ------------------------------------------------------------ payment

  Widget _phonePayment(BuildContext context, BooksSnapshot s) {
    final accounts = s.accounts;
    if (accounts.isEmpty) return const SizedBox.shrink();
    final account = s.accountById[_accountId] ?? accounts.first;
    final title = isExpense ? 'Paid from' : 'Received in';
    return FormSection(title: 'Payment', children: [
      FieldTile(
        key: const Key('payment-account'),
        label: title,
        value: _unpaid ? 'Not paid yet' : '${account.name}${account.kind == 'cash' ? '' : ' · $_mode'}',
        caption: _unpaid ? 'Shows as owed to the supplier until you record a payment' : null,
        onTap: () async {
          final id = await showChoiceSheet<int>(context,
              title: title,
              selected: _unpaid ? _ExpenseFormScreenState._notPaid : account.id,
              options: [
                for (final a in accounts)
                  ChoiceOption(a.id, a.name,
                      icon: a.kind == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined),
                if (isExpense)
                  const ChoiceOption(_ExpenseFormScreenState._notPaid, 'Not paid yet',
                      subtitle: 'Shows as owed to the supplier', icon: Icons.schedule_rounded),
              ]);
          if (id == null || !context.mounted) return;
          if (id == _ExpenseFormScreenState._notPaid) return _touch(() => _unpaid = true);
          final a = accounts.firstWhere((a) => a.id == id);
          var mode = a.kind == 'cash' ? 'Cash' : (_mode == 'Cash' ? 'UPI' : _mode);
          if (a.kind != 'cash' && context.mounted) {
            final m = await showChoiceSheet<String>(context,
                title: 'How was it paid?',
                selected: mode,
                options: [for (final m in paymentModes) if (m != 'Cash') ChoiceOption(m, m)]);
            if (m != null) mode = m;
          }
          if (!mounted) return;
          _touch(() {
            _unpaid = false;
            _accountId = id;
            _mode = mode;
          });
        },
      ),
    ]);
  }

  // ------------------------------------------------------------ more

  Widget _phoneMoreSection(BuildContext context) {
    Widget add(String label, IconData icon, VoidCallback onTap, {Key? key}) => ListTile(
          key: key,
          minTileHeight: kTapTarget + 4,
          leading: Icon(icon, color: context.cs.primary),
          title: Text(label, style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w600)),
          onTap: onTap,
        );
    return FormSection(title: 'More details', children: [
      if (_showNotes)
        PhoneTextField(
          label: 'Note',
          controller: _notes,
          fieldKey: const Key('expense-notes'),
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => _touch(() {}),
        )
      else
        add('Add a note', Icons.notes_rounded, () => _touch(() => _showNotes = true), key: const Key('add-note')),
      if (BillAttachments.supported) ...[
        add('Attach a photo of the bill', Icons.add_a_photo_outlined, () => _pickFiles(images: true)),
        add('Attach a file', Icons.attach_file_rounded, () => _pickFiles(images: false)),
      ],
      if (BillAttachments.supported) const DeviceOnlyNote(),
      if (_fileChips() case final chips?)
        Padding(padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, Space.md), child: chips),
    ]);
  }
}
