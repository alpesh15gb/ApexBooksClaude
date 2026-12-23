part of 'invoice_pdf.dart';

// ---------------------------------------------------------------------------
// Ruled: a full-page bill-book layout. Column rules run to the foot of the
// page however few items there are, totals and signature sit at the bottom,
// and long invoices carry their running total from page to page.
//
// The library's MultiPage cannot stretch a table to the page foot, so rows
// are measured and paged here.
// ---------------------------------------------------------------------------

const _rNavy = PdfColor.fromInt(0xFF1E3A5F);
const _rNavyTint = PdfColor.fromInt(0xFFEAF0F7);
const _rGrey = PdfColor.fromInt(0xFFF0F0F0);

/// A printed row: an item, or the rest of a very long description.
class _RuledRow {
  _RuledRow(this.index, this.description, {this.first = true});
  final int index;
  final String description;
  final bool first;
  double height = 0;
}

List<pw.Page> _ruledPages(_DocData d, PdfFonts fonts, PdfPageFormat format, {required bool colour}) {
  final b = d.b;
  final t = d.t;
  final type = d.type;
  final registered = b.isGstRegistered;
  // An older invoice that charged tax still shows it, so the paper always
  // agrees with the total.
  final tax = d.hasTax;
  final disc = d.hasLineDiscount;
  final hsn = (registered || tax) && d.lines.any((l) => l.hsn.isNotEmpty);

  final accent = colour ? _rNavy : PdfColors.black;
  final headFill = colour ? _rNavy : _rGrey;
  final headInk = colour ? PdfColors.white : PdfColors.black;
  final softFill = colour ? _rNavyTint : _rGrey;
  final outer = pw.BorderSide(color: accent, width: 1);
  final side = pw.BorderSide(color: accent, width: 0.6);
  final hair = pw.BorderSide(color: colour ? const PdfColor.fromInt(0xFFB8C4D3) : PdfColors.grey500, width: 0.35);

  const ink = PdfColors.black;
  const body = pw.TextStyle(fontSize: 8.5, color: ink);
  const small = pw.TextStyle(fontSize: 7.5, color: PdfColors.grey800);
  final bold = pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: ink);
  final label = pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: accent);
  const pad = pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4);

  const margin = 24.0;
  const footerHeight = 16.0;
  final width = format.width - margin * 2;
  // Room inside the frame, less a point so rounding never spills a page.
  final frame = format.height - margin * 2 - footerHeight - 3;

  pw.Widget kv(String k, String v, {double w = 74}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.3),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(width: w, child: pw.Text(k, style: small)),
        pw.Expanded(child: pw.Text(v, style: bold)),
      ],
    ),
  );

  // ----- Letterhead, title and party boxes (first page).
  pw.Widget letterhead() {
    final logo = _logo(b, height: 52, width: 90);
    final centred = !colour && logo == null;
    final align = centred ? pw.TextAlign.center : pw.TextAlign.left;
    final ids = [
      if (registered) 'GSTIN: ${b.gstin}',
      if (b.pan.isNotEmpty) 'PAN: ${b.pan}',
      if (registered && b.stateCode.isNotEmpty) 'State: ${stateName(b.stateCode)} (${b.stateCode})',
    ].join('   |   ');
    return pw.Padding(
      padding: const pw.EdgeInsets.fromLTRB(10, 9, 10, 9),
      child: pw.Row(
        children: [
          if (logo != null) ...[logo, pw.SizedBox(width: 12)],
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: centred ? pw.CrossAxisAlignment.center : pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  b.name,
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: accent),
                  textAlign: align,
                ),
                pw.SizedBox(height: 2),
                if (b.address.isNotEmpty) pw.Text(b.address, style: body, textAlign: align),
                if (d.contactLine.isNotEmpty) pw.Text(d.contactLine, style: body, textAlign: align),
                if (ids.isNotEmpty) ...[pw.SizedBox(height: 2), pw.Text(ids, style: bold, textAlign: align)],
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget party(String head, String address, {bool full = true}) => pw.Padding(
    padding: const pw.EdgeInsets.all(6),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(head, style: label),
        pw.SizedBox(height: 2),
        pw.Text(d.partyName, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: ink)),
        if (address.isNotEmpty) pw.Text(address, style: body),
        if (full && t.partyPhone.isNotEmpty) pw.Text('Phone: ${t.partyPhone}', style: body),
        if (full && t.partyGstin.isNotEmpty) pw.Text('GSTIN: ${t.partyGstin}', style: bold),
      ],
    ),
  );

  final details = <(String, String)>[
    (type == TxnType.saleInvoice ? 'Invoice no.' : '${type.shortLabel} no.', d.number),
    ('Date', dateShort(t.date)),
    if (t.dueDate != null) (d.dueLabel, dateShort(t.dueDate!)),
    if (t.refNo.isNotEmpty) ('Reference', t.refNo),
    if ((registered || tax) && d.placeOfSupplyWithCode.isNotEmpty) ('Place of supply', d.placeOfSupplyWithCode),
    if (registered && type == TxnType.saleInvoice) ('Reverse charge', 'No'),
  ];

  pw.Widget firstHead() => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    mainAxisSize: pw.MainAxisSize.min,
    children: [
      letterhead(),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: pw.BoxDecoration(color: headFill, border: pw.Border(top: side, bottom: side)),
        child: pw.Row(
          children: [
            pw.Expanded(child: pw.SizedBox()),
            pw.Text(
              d.title,
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: headInk, letterSpacing: 1),
            ),
            pw.Expanded(
              child: pw.Text(
                registered && type == TxnType.saleInvoice ? 'Original for recipient' : '',
                style: pw.TextStyle(fontSize: 7, color: headInk),
                textAlign: pw.TextAlign.right,
              ),
            ),
          ],
        ),
      ),
      pw.Table(
        border: pw.TableBorder(verticalInside: side, bottom: side),
        columnWidths: {
          0: const pw.FlexColumnWidth(5),
          if (d.showShipTo) 1: const pw.FlexColumnWidth(4.4),
          d.showShipTo ? 2 : 1: const pw.FlexColumnWidth(4.4),
        },
        children: [
          pw.TableRow(
            children: [
              party(d.purchaseSide ? 'Supplier' : 'Bill to', t.billingAddress),
              if (d.showShipTo) party('Ship to', t.shippingAddress, full: false),
              pw.Padding(
                padding: const pw.EdgeInsets.all(6),
                child: pw.Column(children: [for (final r in details) kv(r.$1, r.$2)]),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  pw.Widget nextHead() => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    decoration: pw.BoxDecoration(border: pw.Border(bottom: side)),
    child: pw.Row(
      children: [
        pw.Expanded(child: pw.Text(b.name, style: bold)),
        pw.Text('${d.title} ${d.number}  dated ${dateShort(t.date)}', style: body),
      ],
    ),
  );

  // ----- Items.
  final scratch = PdfDocument();
  final scratchPage = PdfPage(scratch, pageFormat: format);
  final measureIn = pw.Context(
    document: scratch,
    page: scratchPage,
    canvas: scratchPage.getGraphics(),
  ).inheritFromAll([fonts.theme]);
  double sum(double Function(TxnLine) f) => round2(d.lines.fold<double>(0, (a, x) => a + f(x)));

  /// A figure column wide enough for its longest number, so none wraps.
  pw.FixedColumnWidth fit(double min, Iterable<String> texts) {
    var w = min;
    for (final s in texts) {
      final size = pw.Widget.measure(pw.Text(s, style: bold), context: measureIn).x + 11;
      if (size > w) w = size;
    }
    return pw.FixedColumnWidth(w);
  }

  const l = pw.TextAlign.left, c = pw.TextAlign.center, r = pw.TextAlign.right;
  final cols = <(String, pw.TableColumnWidth, pw.TextAlign)>[
    ('No.', const pw.FixedColumnWidth(26), c),
    ('Description', const pw.FlexColumnWidth(4.4), l),
    if (hsn) ('HSN/SAC', fit(50, [for (final x in d.lines) x.hsn]), c),
    ('Qty', fit(40, [for (final x in d.lines) qtyFmt(x.qty), qtyFmt(sum((x) => x.qty))]), r),
    ('Unit', fit(32, [for (final x in d.lines) x.unit]), c),
    ('Rate', fit(50, [for (final x in d.lines) inrPlain(x.rate)]), r),
    if (disc) ('Disc.', fit(40, [inrPlain(sum((x) => x.discount))]), r),
    if (tax) ('Taxable', fit(54, [inrPlain(sum((x) => x.taxable))]), r),
    if (tax) ('GST', fit(32, [for (final x in d.lines) rateLabel(x.taxRate)]), r),
    ('Amount', fit(60, [inrPlain(sum((x) => x.total))]), r),
  ];
  final widths = {for (var i = 0; i < cols.length; i++) i: cols[i].$2};

  pw.Widget txt(String s, pw.TextAlign a, [pw.TextStyle? st]) => pw.Padding(
    padding: pad,
    child: pw.Text(s, style: st ?? body, textAlign: a),
  );

  pw.TableRow headRow() => pw.TableRow(
    decoration: pw.BoxDecoration(color: softFill, border: pw.Border(bottom: side)),
    verticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: [
      for (final col in cols)
        txt(col.$1, col.$3, pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: accent)),
    ],
  );

  pw.TableRow itemRow(_RuledRow row) {
    final x = d.lines[row.index];
    String only(String s) => row.first ? s : '';
    return pw.TableRow(
      decoration: pw.BoxDecoration(border: pw.Border(bottom: hair)),
      children: [
        txt(only('${row.index + 1}'), c),
        pw.Padding(
          padding: pad,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (row.first) pw.Text(x.name, style: bold),
              if (row.description.isNotEmpty) pw.Text(row.description, style: small),
            ],
          ),
        ),
        if (hsn) txt(only(x.hsn), c),
        txt(only(qtyFmt(x.qty)), r),
        txt(only(x.unit), c),
        txt(only(inrPlain(x.rate)), r),
        if (disc) txt(only(x.discount == 0 ? '-' : inrPlain(x.discount)), r),
        if (tax) txt(only(inrPlain(x.taxable)), r),
        if (tax) txt(only(rateLabel(x.taxRate)), r),
        txt(only(inrPlain(x.total)), r, bold),
      ],
    );
  }

  /// A row with words under Description and a figure under Amount.
  pw.TableRow carryRow(String text, double amount, {bool top = false}) => pw.TableRow(
    decoration: pw.BoxDecoration(border: top ? pw.Border(top: side) : pw.Border(bottom: hair)),
    children: [
      for (var i = 0; i < cols.length; i++)
        i == 1
            ? txt(text, r, bold)
            : i == cols.length - 1
            ? txt(inrPlain(amount), r, bold)
            : pw.SizedBox(),
    ],
  );

  pw.TableRow totalRow() {
    final units = d.lines.map((x) => x.unit).toSet();
    return pw.TableRow(
      decoration: pw.BoxDecoration(color: softFill, border: pw.Border(top: side, bottom: side)),
      children: [
        pw.SizedBox(),
        txt('Total', r, bold),
        if (hsn) pw.SizedBox(),
        txt(units.length == 1 ? qtyFmt(sum((x) => x.qty)) : '', r, bold),
        txt(units.length == 1 ? units.first : '', c, bold),
        pw.SizedBox(),
        if (disc) txt(inrPlain(sum((x) => x.discount)), r, bold),
        if (tax) txt(inrPlain(sum((x) => x.taxable)), r, bold),
        if (tax) pw.SizedBox(),
        txt(inrPlain(sum((x) => x.total)), r, bold),
      ],
    );
  }

  pw.Widget table(List<pw.TableRow> rows) =>
      pw.Table(border: pw.TableBorder(verticalInside: side), columnWidths: widths, children: rows);

  // ----- Foot of the last page.
  pw.Widget amount(String k, String v, {bool strong = false}) {
    final st = strong ? pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold, color: accent) : body;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.2),
      child: pw.Row(children: [pw.Expanded(child: pw.Text(k, style: st)), pw.Text(v, style: st)]),
    );
  }

  final sums = d.gst && !tax ? d.subtotalRows.where((r) => r.$1 != 'CGST' && r.$1 != 'SGST' && r.$1 != 'IGST').toList() : d.subtotalRows;

  pw.Widget foot() => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    mainAxisSize: pw.MainAxisSize.min,
    children: [
      pw.Table(
        border: pw.TableBorder(verticalInside: side, bottom: side),
        columnWidths: const {0: pw.FlexColumnWidth(6), 1: pw.FlexColumnWidth(4)},
        children: [
          pw.TableRow(
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.all(6),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Amount in words', style: label),
                    pw.SizedBox(height: 2),
                    pw.Text(amountInWords(t.total), style: bold),
                    if (tax) ...[
                      pw.SizedBox(height: 7),
                      pw.TableHelper.fromTextArray(
                        headers: d.taxHeaders,
                        data: d.taxRows,
                        border: pw.TableBorder.all(color: accent, width: 0.4),
                        headerStyle: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: accent),
                        headerDecoration: pw.BoxDecoration(color: softFill),
                        cellStyle: const pw.TextStyle(fontSize: 7.5, color: ink),
                        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
                        headerPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
                        cellAlignment: pw.Alignment.centerRight,
                        headerAlignment: pw.Alignment.centerRight,
                      ),
                    ],
                  ],
                ),
              ),
              pw.Padding(
                padding: pw.EdgeInsets.only(top: sums.isEmpty ? 0 : 4, bottom: d.showPaid ? 4 : 0),
                child: pw.Column(
                  children: [
                    for (final x in sums) amount(x.$1, x.$2),
                    pw.Container(
                      margin: pw.EdgeInsets.only(top: sums.isEmpty ? 0 : 3, bottom: d.showPaid ? 3 : 0),
                      padding: const pw.EdgeInsets.symmetric(vertical: 3),
                      decoration: pw.BoxDecoration(
                        color: softFill,
                        border: pw.Border(top: sums.isEmpty ? pw.BorderSide.none : side, bottom: side),
                      ),
                      child: amount('Total', inr(t.total), strong: true),
                    ),
                    if (d.showPaid) amount(type.paidLabel, inr(t.paid)),
                    if (d.showPaid) amount('Balance due', inr(d.balance)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      pw.Table(
        border: pw.TableBorder(verticalInside: side),
        columnWidths: const {0: pw.FlexColumnWidth(6), 1: pw.FlexColumnWidth(4)},
        children: [
          pw.TableRow(
            verticalAlignment: pw.TableCellVerticalAlignment.full,
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.all(6),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          if (d.showBank) ...[
                            pw.Text('Bank details', style: label),
                            for (final x in d.bankRows) kv(x.$1, x.$2, w: 34),
                            pw.SizedBox(height: 5),
                          ],
                          if (t.notes.isNotEmpty) ...[
                            pw.Text('Notes', style: label),
                            pw.Text(t.notes, style: small),
                            pw.SizedBox(height: 5),
                          ],
                          if (t.terms.isNotEmpty) ...[
                            pw.Text('Terms', style: label),
                            pw.Text(t.terms, style: small),
                          ],
                        ],
                      ),
                    ),
                    if (d.showUpi)
                      pw.Column(
                        children: [
                          _qr(d.upiData, 60),
                          pw.SizedBox(height: 2),
                          pw.Text('Scan to pay', style: small),
                        ],
                      ),
                  ],
                ),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.all(6),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('For ${b.name}', style: bold, textAlign: pw.TextAlign.right),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        _signature(b, 36),
                        if (b.signatory.isNotEmpty) pw.Text(b.signatory, style: body),
                        pw.Text('Authorised signatory', style: small),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  // ----- Measure, then share the rows out over pages.
  double h(pw.Widget w) =>
      pw.Widget.measure(w, context: measureIn, constraints: pw.BoxConstraints(minWidth: width, maxWidth: width)).y;

  final rows = <_RuledRow>[];
  for (var i = 0; i < d.lines.length; i++) {
    final parts = _splitText(d.lines[i].description, 700);
    for (var k = 0; k < parts.length; k++) {
      final row = _RuledRow(i, parts[k], first: k == 0);
      row.height = h(table([itemRow(row)]));
      rows.add(row);
    }
  }
  final headH = h(table([headRow()]));
  final carryH = h(table([carryRow('Carried to next page', 0)]));
  final lastH = h(table([totalRow()])) + h(foot());
  final firstRoom = frame - h(firstHead()) - headH;
  final nextRoom = frame - h(nextHead()) - headH - carryH;

  final pages = <List<_RuledRow>>[[]];
  var used = 0.0;
  double room() => pages.length == 1 ? firstRoom : nextRoom;
  for (final row in rows) {
    // Always leave space to carry the total over.
    if (pages.last.isNotEmpty && used + row.height > room() - carryH) {
      pages.add([]);
      used = 0;
    }
    pages.last.add(row);
    used += row.height;
  }
  if (used + lastH > room()) {
    // The foot needs its own page; take the last item along so that page
    // is never empty.
    final moved = pages.last.length > 1 ? [pages.last.removeLast()] : <_RuledRow>[];
    pages.add(moved);
  }

  final built = <pw.Page>[];
  var running = 0.0;
  for (var p = 0; p < pages.length; p++) {
    final first = p == 0, last = p == pages.length - 1;
    final before = running;
    for (final row in pages[p]) {
      if (row.first) running = round2(running + d.lines[row.index].total);
    }
    final after = running;
    final filled = pages[p].fold<double>(0, (a, x) => a + x.height);
    final gap = (first ? firstRoom : nextRoom) - filled - (last ? lastH : carryH);
    assert(gap > -0.5, 'page ${p + 1} overflows by ${-gap}');
    built.add(
      pw.Page(
        pageFormat: format,
        theme: fonts.theme,
        margin: const pw.EdgeInsets.all(margin),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              // Drawn last, so shaded rows never cover the frame.
              foregroundDecoration: pw.BoxDecoration(border: pw.Border.fromBorderSide(outer)),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                mainAxisSize: pw.MainAxisSize.min,
                children: [
                  first ? firstHead() : nextHead(),
                  table([
                    headRow(),
                    if (!first) carryRow('Brought from previous page', before),
                    for (final row in pages[p]) itemRow(row),
                    if (gap > 0)
                      pw.TableRow(children: [for (final _ in cols) pw.SizedBox(height: gap)]),
                    last ? totalRow() : carryRow('Carried to next page', after, top: true),
                  ]),
                  if (last) foot(),
                ],
              ),
            ),
            pw.Spacer(),
            pw.SizedBox(
              height: footerHeight - 4,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('This is a computer generated document.', style: small),
                  pw.Text('Page ${p + 1} of ${pages.length}', style: small),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  return built;
}

/// Breaks [text] into parts of at most [max] characters, at spaces where it
/// can, so one very long description can run over a page.
List<String> _splitText(String text, int max) {
  final parts = <String>[];
  var rest = text;
  while (rest.length > max) {
    var cut = rest.lastIndexOf(RegExp(r'\s'), max);
    if (cut <= 0) cut = max;
    parts.add(rest.substring(0, cut).trimRight());
    rest = rest.substring(cut).trimLeft();
  }
  return [...parts, rest];
}
